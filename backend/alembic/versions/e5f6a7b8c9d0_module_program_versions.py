"""версии программы: modules.program_code и modules.serves_new (#35)

Revision ID: e5f6a7b8c9d0
Revises: c7d8e9f0a1b2
Create Date: 2026-12-11

Новая версия контента программы (v2 поверх работающей v1) кладётся отдельной записью modules,
чтобы начатые маршруты не переключались посреди прохождения:
  * program_code — канонический код программы (content/programs.yaml), его видят клиенты;
    у существующих записей = code;
  * serves_new — запись отдаётся новым записям на программу и показывается в каталоге;
    у существующих true, дальше выставляет загрузчик контента по реестру.

Миграция только добавляет колонки и ничего не удаляет: откат кода на предыдущий образ безопасен,
старый код колонок не читает.
"""
from alembic import op
import sqlalchemy as sa

revision = "e5f6a7b8c9d0"
down_revision = "c7d8e9f0a1b2"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("modules") as b:
        b.add_column(sa.Column("program_code", sa.String(length=16), nullable=True))
        b.add_column(sa.Column("serves_new", sa.Boolean(), nullable=False, server_default="1"))
    op.execute("UPDATE modules SET program_code = code WHERE program_code IS NULL")


def downgrade() -> None:
    with op.batch_alter_table("modules") as b:
        b.drop_column("serves_new")
        b.drop_column("program_code")
