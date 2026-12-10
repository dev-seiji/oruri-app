import Foundation
import Testing
@testable import Oruri

/// Trava da limpeza por IA: ela pode arrumar o texto, mas não mudar o que foi dito.
/// Os casos "não pode" vieram de erros reais do llama3.2 nos testes de 23 out 2026.
@Suite struct CleanupSafetyTests {
    func safe(_ original: String, _ cleaned: String, edits: Bool = false) -> Bool {
        LLMCleanup.isSafe(original: original, cleaned: cleaned, allowEdits: edits)
    }

    // MARK: Pode

    @Test func punctuationAndCapitalsAreFine() {
        #expect(safe("manda o relatório para o paulo amanhã de manhã", "Manda o relatório para o Paulo amanhã de manhã."))
    }

    @Test func spellingFixesAreFine() {
        #expect(safe("manda o relatorio amanha", "Manda o relatório amanhã."))
    }

    @Test func listFormattingIsFine() {
        #expect(safe("comprar pão, café e leite", "- Comprar pão\n- café\n- leite"))
    }

    @Test func spokenCorrectionsAreFine() {
        #expect(safe("manda pro Pedro, errei, pro Paulo", "Manda pro Paulo.", edits: true))
        #expect(safe("a reunião é às 3, não, às 4", "A reunião é às 4.", edits: true))
    }

    // MARK: Não pode

    @Test func droppedWordsAreBlocked() {
        // Visto ao vivo em 1 nov 2026: "amanhã de manhã" virou só "amanhã".
        #expect(!safe("Manda o relatório para o Paulo amanhã de manhã.", "Manda o relatório para o Paulo amanhã.", edits: true))
    }

    @Test func answeringInsteadOfCleaningIsBlocked() {
        // Visto ao vivo: o llama3.2 respondeu a frase em vez de arrumar.
        #expect(!safe("cara, você viu o que aconteceu ontem no jogo", "Sim, eu vi, vocês perderam para o São Paulo, certo?", edits: true))
        #expect(!safe("o que quer dizer isso?", "Eu queria dizer que estou com fome, mas falei errado, quero dizer que estou com sede.", edits: true))
    }

    @Test func inventedCorrectionIsBlocked() {
        #expect(!safe("o cliente pediu um desconto de 15% no contrato de 12 meses",
                      "o cliente pediu um desconto de 15% no contrato de 12 meses, mas falei errado, o desconto é de 20%, certo.", edits: true))
    }

    @Test func correctionMustDropTheWrongPart() {
        // Visto ao vivo: a IA tirou só o "errei" e deixou os dois nomes.
        #expect(!safe("manda pro Pedro, errei, pro Paulo", "Manda pro Pedro, pro Paulo.", edits: true))
        // Visto ao vivo: ficou com a versão errada.
        #expect(!safe("manda pro Pedro, errei, pro Paulo", "Manda pro Pedro.", edits: true))
        #expect(!safe("a reunião é na quinta, quer dizer, na sexta às 10:30", "A reunião é na quinta às 10:30.", edits: true))
        #expect(safe("a reunião é na quinta, quer dizer, na sexta às 10:30", "A reunião é na sexta às 10:30.", edits: true))
    }

    @Test func invertedRepetitionIsBlocked() {
        #expect(!safe("Manda o relatório para o Paulo amanhã de manhã.", "Manda o relatório para o Paulo de manhã de manhã."))
    }

    @Test func rewordingIsBlocked() {
        #expect(!safe("Avisa a equipe que a reunião mudou para quinta-feira às 3 da tarde.",
                      "Avisa a equipe que a reunião será na quinta-feira às 3 da tarde."))
    }

    @Test func numbersCannotChange() {
        #expect(!safe("A reunião é às 3 da tarde.", "A reunião é às 4 da tarde."))
        #expect(!safe("Custa 25 reais.", "Custa reais."))
        #expect(!safe("A versão 0.2.1 saiu.", "A versão 0.2 saiu."))
    }

    @Test func namesCannotDisappear() {
        #expect(!safe("Fala com o Paulo amanhã.", "Fala com ele amanhã."))
    }

    @Test func negationCannotBeAddedOrDropped() {
        #expect(!safe("Eu vou na reunião.", "Eu não vou na reunião."))
        #expect(!safe("Eu não vou na reunião.", "Eu vou na reunião."))
    }

    @Test func wordOrderCannotChange() {
        #expect(!safe("o Pedro ligou para o Paulo ontem à noite", "O Paulo ligou para o Pedro ontem à noite."))
    }

    @Test func inventedWordsAreBlocked() {
        #expect(!safe("eu gosto de café", "eu gosto do youtube e de café"))
    }

    /// Item 24: no modo que melhora as frases, a ordem e as palavras podem mudar, os fatos não.
    @Test func improveKeepsFacts() {
        let original = "então eu acho que a reunião com o Pedro mudou para quinta às 10:30 da manhã"
        #expect(LLMCleanup.keepsFacts(original: original, improved: "A reunião com o Pedro mudou para quinta, às 10:30.", allowEdits: false))
        #expect(!LLMCleanup.keepsFacts(original: original, improved: "A reunião com o Pedro mudou para quinta, às 11:30.", allowEdits: false))
        #expect(!LLMCleanup.keepsFacts(original: original, improved: "A reunião mudou para quinta, às 10:30.", allowEdits: false))
        #expect(!LLMCleanup.keepsFacts(original: original, improved: "A reunião com o Pedro não mudou para quinta, às 10:30.", allowEdits: false))
        #expect(!LLMCleanup.keepsFacts(original: "vamos amanhã de manhã", improved: "Vamos amanhã de manhã de manhã.", allowEdits: false))
        #expect(LLMCleanup.systemPrompt(language: "Portuguese", smartFormatting: false, spokenEdits: false, improve: true).contains("rewrite confusing sentences"))
        #expect(!LLMCleanup.systemPrompt(language: "Portuguese", smartFormatting: false, spokenEdits: false).contains("rewrite confusing sentences"))
    }

    static let spokenStart = "então eu queria te explicar como o aplicativo funciona hoje, não, como ele deveria funcionar quando a pessoa fala bastante. primeiro ela segura a tecla e começa a falar sem parar."
    static let spokenMiddle = " depois o texto precisa aparecer inteiro na tela, com todas as ideias na ordem certa. também queria que o histórico guardasse tudo, porque às vezes eu preciso voltar e conferir o que foi dito."
    static let spokenEnd = " e por último o mais importante é que nada do final pode sumir, senão a mensagem fica sem sentido para quem recebe."

    /// Caso real (10 dez 2026): 87 palavras faladas, 31 entregues, e o modo que melhora as frases aceitava.
    @Test(arguments: [true, false]) func truncatedLongTextIsBlockedInBothModes(edits: Bool) {
        let spoken = Self.spokenStart + Self.spokenMiddle + Self.spokenEnd
        #expect(!LLMCleanup.keepsFacts(original: spoken, improved: Self.spokenStart, allowEdits: edits))
        #expect(!safe(spoken, Self.spokenStart, edits: edits))
        // Quase do tamanho certo, mas sem o final.
        #expect(!LLMCleanup.keepsFacts(original: spoken, improved: Self.spokenStart + Self.spokenMiddle, allowEdits: edits))
        #expect(!safe(spoken, Self.spokenStart + Self.spokenMiddle, edits: edits))
    }

    /// De ponta a ponta com uma IA falsa: ela devolve 31 das 87 palavras e o que segue para a colagem é o original.
    @MainActor @Test(arguments: [true, false]) func truncatedAIAnswerDeliversTheOriginal(improve: Bool) async throws {
        let spoken = Self.spokenStart + Self.spokenMiddle + Self.spokenEnd
        #expect(spoken.split(separator: " ").count == 87)
        #expect(Self.spokenStart.split(separator: " ").count == 31)
        var settings = Settings()
        settings.cleanupEngine = "Groq"
        settings.improveWording = improve
        var calls = 0
        // Na conferência de sentido ela diz "SAME", para só a trava poder barrar o corte.
        let ai: LLMCleanup.Ask = { text, _ in
            calls += 1
            return text.hasPrefix("A:") ? "SAME" : Self.spokenStart
        }
        let cleaned = try await LLMCleanup.clean(spoken, settings: settings, ask: ai)
        #expect(cleaned == spoken)
        #expect(calls == (improve ? 2 : 1)) // reescrita rejeitada + limpeza normal, ou só a limpeza
        let delivered = await DictationController.cleanOrKeep(spoken, settings: settings, ask: ai) { Issue.record($0) }
        #expect(delivered == spoken)
    }

    @MainActor @Test(arguments: [true, false]) func failedOrTimedOutAIDeliversTheOriginal(improve: Bool) async {
        let spoken = Self.spokenStart + Self.spokenMiddle + Self.spokenEnd
        var settings = Settings()
        settings.cleanupEngine = "Groq"
        settings.improveWording = improve
        let failures: [Error] = [URLError(.timedOut), LLMCleanup.CleanupError.bad("Groq cleanup failed")]
        for failure in failures {
            var reported = 0
            let delivered = await DictationController.cleanOrKeep(spoken, settings: settings, ask: { _, _ in throw failure }) { _ in reported += 1 }
            #expect(delivered == spoken)
            #expect(reported == 1)
        }
    }

    @Test func completeRewriteOfLongTextIsAccepted() {
        let spoken = Self.spokenStart + Self.spokenMiddle + Self.spokenEnd
        let rewrite = "Queria te explicar como o aplicativo deveria funcionar quando a pessoa fala bastante. Primeiro, ela segura a tecla e começa a falar sem parar. Depois, o texto precisa aparecer inteiro na tela, com as ideias na ordem certa. Também queria que o histórico guardasse tudo, porque às vezes preciso voltar para conferir o que foi dito. Por último, o mais importante: nada do final pode sumir, senão a mensagem fica sem sentido para quem a recebe."
        #expect(LLMCleanup.keepsFacts(original: spoken, improved: rewrite, allowEdits: true))
        #expect(LLMCleanup.keepsFacts(original: spoken, improved: spoken, allowEdits: false))
        #expect(safe(spoken, spoken, edits: false))
    }

    @Test func oneCorrectionDoesNotExcuseLosingOtherNamesAndNumbers() {
        let spoken = "a reunião é às 3, não, às 4 com o Pedro e a Marina na sala 12"
        #expect(LLMCleanup.keepsFacts(original: spoken, improved: "A reunião é às 4 com o Pedro e a Marina na sala 12.", allowEdits: true))
        #expect(!LLMCleanup.keepsFacts(original: spoken, improved: "A reunião é às 4 com o pessoal na sala.", allowEdits: true))
    }

    @Test func losingOnlyTheLastSentenceIsBlocked() {
        let spoken = Self.spokenStart + Self.spokenMiddle + " mas não manda nada para o cliente ainda, espera chegar minha confirmação."
        let cut = Self.spokenStart + Self.spokenMiddle
        #expect(!LLMCleanup.keepsWholeText(original: spoken, result: cut, correcting: true))
    }

    @Test func fixedSpellingAndCompoundNamesAreNotLost() {
        #expect(LLMCleanup.keepsFacts(original: "fala com o Joao e o Mateus", improved: "Fala com o João e o Matheus.", allowEdits: false))
        #expect(LLMCleanup.keepsFacts(original: "manda pro João Silva, não, pro Pedro Costa", improved: "Manda pro Pedro Costa.", allowEdits: true))
    }

    /// A Groq aposenta modelos: o Oruri escolhe um que exista, seguindo a preferência, e nunca o Whisper.
    @Test func picksAnAvailableGroqModel() {
        #expect(LLMCleanup.pickGroqModel(from: ["whisper-large-v3", "openai/gpt-oss-20b", "openai/gpt-oss-120b"]) == "openai/gpt-oss-120b")
        #expect(LLMCleanup.pickGroqModel(from: ["whisper-large-v3", "llama-guard-4-12b", "some-new-model"]) == "some-new-model")
        #expect(LLMCleanup.pickGroqModel(from: ["whisper-large-v3-turbo"]) == nil)
    }
}
