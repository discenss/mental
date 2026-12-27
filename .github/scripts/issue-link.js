// Проверка «PR привязан к задаче» (#61). Вызывается из .github/workflows/issue-link.yml
// через actions/github-script: module.exports({github, context, core}).
//
// Правила:
//  1. В описании PR есть Closes/Fixes/Resolves/Refs #N (или ссылка на issues/N этого репо).
//  2. Каждый N — существующая ОТКРЫТАЯ задача (не PR).
//  3. Нет (#N) в заголовке и коммиты без #N — только предупреждения: в main попадает
//     squash-коммит с номером PR, а PR связан с задачей через Closes.
// Ошибка → комментарий в PR с упоминанием автора и инструкцией (его читает и ИИ-агент автора).

const MARKER = '<!-- issue-link-check -->';
const KEYWORDS = /\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?|refs?|part of)\b[:\s]+((?:#\d+[\s,]*(?:and\s+)?)+)/gi;
const SKIP_AUTHORS = new Set(['dependabot[bot]', 'github-actions[bot]']);

function linkedNumbers(body, owner, repo) {
  const nums = new Set();
  const text = (body || '').replace(/<!--[\s\S]*?-->/g, ''); // пример «Closes #123» в шаблоне — в комментарии
  for (const m of text.matchAll(KEYWORDS)) {
    for (const n of m[1].matchAll(/#(\d+)/g)) nums.add(Number(n[1]));
  }
  const url = new RegExp(`(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?|refs?)[:\\s]+https://github\\.com/${owner}/${repo}/issues/(\\d+)`, 'gi');
  for (const m of text.matchAll(url)) nums.add(Number(m[1]));
  return [...nums];
}

module.exports = async ({ github, context, core, prNumber, dryRun = false }) => {
  const { owner, repo } = context.repo;
  const number = prNumber || context.payload.pull_request?.number;
  const { data: pr } = await github.rest.pulls.get({ owner, repo, pull_number: number });
  const author = pr.user.login;
  if (SKIP_AUTHORS.has(author)) {
    core.info(`PR #${number} от ${author} — проверка не нужна`);
    return { ok: true, skipped: true };
  }

  const errors = [];
  const warnings = [];
  const nums = linkedNumbers(pr.body, owner, repo);
  const open = [];
  if (nums.length === 0) {
    errors.push('В описании PR нет ссылки на задачу (`Closes #N`).');
  }
  for (const n of nums) {
    try {
      const { data: issue } = await github.rest.issues.get({ owner, repo, issue_number: n });
      if (issue.pull_request) errors.push(`#${n} — это pull request, а не задача.`);
      else if (issue.state !== 'open') errors.push(`Задача #${n} закрыта — нужна открытая задача.`);
      else open.push(n);
    } catch (e) {
      errors.push(`Задачи #${n} в репозитории нет.`);
    }
  }
  const titleNums = [...pr.title.matchAll(/#(\d+)/g)].map((m) => Number(m[1]));
  if (open.length && !titleNums.some((n) => open.includes(n))) {
    warnings.push(`В заголовке PR нет номера задачи — желательно добавить в конец \`(#${open[0]})\`.`);
  }

  const commits = await github.paginate(github.rest.pulls.listCommits, { owner, repo, pull_number: number, per_page: 100 });
  const bare = commits.filter((c) => !/#\d+/.test(c.commit.message) && !/^Merge /.test(c.commit.message));
  if (bare.length) {
    warnings.push(`Коммиты без номера задачи (${bare.length}): ` +
      bare.slice(0, 5).map((c) => `\`${c.sha.slice(0, 7)}\` ${c.commit.message.split('\n')[0]}`).join('; ') +
      '. В `main` уйдёт заголовок PR, но в следующих коммитах пишите `(#N)` в первой строке.');
  }

  const ok = errors.length === 0;
  const issueHint = open[0] ? `#${open[0]}` : '#N';
  let body;
  if (ok) {
    body = `${MARKER}\n✓ PR привязан к задаче: ${open.map((n) => `#${n}`).join(', ')}.` +
      (warnings.length ? `\n\n⚠︎ ${warnings.join('\n\n⚠︎ ')}` : '');
  } else {
    body = [
      MARKER,
      `@${author}, PR нельзя влить: **он не привязан к задаче**. В проекте правило — никаких изменений без issue (см. \`CONTRIBUTING.md\`, \`AGENTS.md\`).`,
      '',
      '**Что не так:**',
      ...errors.map((e) => `- ${e}`),
      ...warnings.map((w) => `- ⚠︎ ${w}`),
      '',
      '**Как исправить** (инструкция для автора и его ИИ-агента):',
      `1. Если подходящей задачи нет — создайте её: https://github.com/${owner}/${repo}/issues/new/choose (шаблон по типу работы: content / docs / infra / bug / feature).`,
      `2. В описание этого PR добавьте отдельной строкой: \`Closes ${issueHint}\` (или \`Refs ${issueHint}\`, если PR закрывает задачу частично).`,
      `3. Желательно и в конец заголовка PR добавить \`(${issueHint})\`, например: \`docs(content): материалы «Зеркала» на ревью (${issueHint})\`.`,
      '4. Ничего пушить не нужно: после правки описания и заголовка проверка перезапустится сама и этот комментарий обновится.',
      '',
      'Для следующих PR: сначала задача, потом ветка от свежего `main`, в коммитах и заголовке — `(#N)`, в описании — `Closes #N`.',
    ].join('\n');
  }

  await core.summary.addRaw(body.replace(MARKER, '')).write();
  if (!dryRun) {
    const comments = await github.paginate(github.rest.issues.listComments, { owner, repo, issue_number: number, per_page: 100 });
    const mine = comments.find((c) => c.body && c.body.includes(MARKER));
    if (mine) {
      if (mine.body !== body) await github.rest.issues.updateComment({ owner, repo, comment_id: mine.id, body });
    } else if (!ok) {
      await github.rest.issues.createComment({ owner, repo, issue_number: number, body });
    }
  }
  if (!ok) core.setFailed(errors.join(' '));
  return { ok, errors, warnings, linked: open, body };
};

module.exports.linkedNumbers = linkedNumbers;
