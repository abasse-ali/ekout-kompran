// The guide alone, when only that file changes (see guide.yml):
//   swiftc -o /tmp/guide Tests/Guide/main.swift EkoutKompran/AI/AIGuide.swift && /tmp/guide EkoutKompran/AI/guide.json
import Foundation

guard let data = FileManager.default.contents(atPath: CommandLine.arguments[1]), let guide = AIGuide.read(data) else {
    print("✗ guide illisible : l'app garderait celui qu'elle a")
    exit(1)
}
print("Guide lisible : \(guide.models.families.count) familles de modèles, \(guide.ideas.count) idées.")
