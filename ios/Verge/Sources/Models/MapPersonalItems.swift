import Foundation

extension LifeMapBook {
    // This second layer refers to the five interview sections. It never changes area ratings.
    func personalItems(_ insights: MapInsights) -> [PortraitItem] {
        let answered = reviewAnswers
        return innerPortrait.map { original in
            let inSection = answered.filter { $0.question.section == original.name }
            guard !inSection.isEmpty else { return original }
            let evidence = insights.visible.filter { item in
                item.tone != nil && item.sources.contains { $0.record.question.section == original.name }
            }
            var basis = original.evidence
            for item in evidence {
                guard let tone = item.tone else { continue }
                for source in item.sources where source.record.question.section == original.name {
                    basis[tone, default: []].insert(source.id)
                }
            }
            let state = PortraitItem.State(tones: Set(basis.keys))
            let source = evidence.first?.sources.first { $0.record.question.section == original.name }
            return PortraitItem(id: original.id, name: original.name, icon: original.icon, state: state,
                                caption: state == .blank ? "Есть ответы, пока без оценки" : state.rawValue,
                                fromAI: original.fromAI || evidence.contains(where: \.inferred),
                                source: source?.id ?? original.source ?? inSection.first?.question.number,
                                evidence: basis)
        }
    }
}
