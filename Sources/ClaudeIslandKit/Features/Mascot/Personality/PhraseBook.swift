import Foundation

/// Situations Clawd can talk about. Every category maps to real events from the monitor.
public enum SpeechCategory: String, CaseIterable, Sendable {
    case greeting
    case normal          // green, nothing happening
    case walking
    case working         // Claude Code sessions busy
    case concerned       // yellow
    case usage80, usage90, remaining20
    case reset30min, reset5min, lowUsageResetSoon
    case limitReached, sleeping, resetCompleted
    case weeklyNear
    case disconnected, authFailed
    case noData
    case clicked
    case agentIdle, agentWaiting

    public init(alert: AlertKind) {
        switch alert {
        case .usage80: self = .usage80
        case .usage90: self = .usage90
        case .remaining20: self = .remaining20
        case .reset30min: self = .reset30min
        case .reset5min: self = .reset5min
        case .lowUsageResetSoon: self = .lowUsageResetSoon
        case .limitReached: self = .limitReached
        case .resetCompleted: self = .resetCompleted
        case .weeklyNear: self = .weeklyNear
        case .disconnected: self = .disconnected
        case .authFailed: self = .authFailed
        case .agentIdle: self = .agentIdle
        case .agentWaiting: self = .agentWaiting
        }
    }

    /// Ambient lines are rate-limited by the frequency setting; event lines are not.
    public var isAmbient: Bool {
        switch self {
        case .normal, .walking, .working, .concerned, .sleeping, .noData, .greeting: true
        default: false
        }
    }
}

/// Clawd's lines. Placeholders: {pct} percent used, {left} percent left, {mins} minutes to reset, {account}.
public enum PhraseBook {
    public static func lines(_ c: SpeechCategory, style: PersonalityStyle) -> [String] {
        switch style {
        case .animado: animado[c] ?? []
        case .zen: zen[c] ?? animado[c] ?? []
        case .sarcastico: sarcastico[c] ?? animado[c] ?? []
        }
    }

    public static var totalLineCount: Int {
        [animado, zen, sarcastico].reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } }
    }

    static let animado: [SpeechCategory: [String]] = [
        .greeting: ["E aí, chefe! Clawd na área!", "Bom te ver, chefe! Bora codar?", "Cheguei! Vou ficar de olho nos limites."],
        .normal: ["Tudo sob controle, chefe!", "Hoje estamos produtivos!", "Vou dar uma voltinha.", "Limite de sobra, pode mandar ver!",
                  "Tô de olho em tudo por aqui.", "Que dia lindo pra refatorar!", "Sessão tranquila, chefe.", "Nada de alarme por enquanto!",
                  "Se precisar, é só chamar!", "Mais um commit? Eu apoio!"],
        .walking: ["Esticando as perninhas...", "Patrulha da ilha em andamento!", "Um, dois, um, dois..."],
        .working: ["Deixa comigo, tô compilando!", "Digitando a todo vapor!", "Tem Claude Code trabalhando, hein!", "Bip bop, processando..."],
        .concerned: ["Hmm, já gastamos um bocado...", "Vamos com calma, chefe.", "Metade do limite já foi, hein!", "Tô ficando de olho nesse consumo..."],
        .usage80: ["Chefe, estamos chegando no limite!", "80%! Hora de priorizar, chefe!", "O tanque tá na reserva, chefe!", "Usamos {pct}% da sessão, cuidado!"],
        .usage90: ["ÚLTIMA CHANCE, CHEFE!", "90%! Segura a emoção!", "Só sobrou {left}%! Escolhe bem o próximo prompt!", "ALERTA VERMELHO! {pct}% usado!"],
        .remaining20: ["Só {left}% restante, chefe!", "Tá acabando, chefe! Economiza!", "Restinho de limite, usa com sabedoria!"],
        .reset30min: ["Chefe, daqui a pouco a sessão reseta!", "Faltam {mins} minutos pro reset!", "Meia horinha e a gente renova!"],
        .reset5min: ["SEGURA! ESTÁ QUASE!", "{mins} minutinhos pro reset!", "Contagem regressiva! Quase lá!"],
        .lowUsageResetSoon: ["Chefe, você usou só {pct}% da sessão e ela já vai resetar em {mins} minutos! VAMO USAR ESSA PARADA, TACA NO ULTRA!",
                             "Só {pct}% usado e o reset vem aí! Bora aproveitar, chefe!", "Limite sobrando e o relógio correndo! Manda tarefa!"],
        .limitReached: ["Não aguento mais, chefe...", "Vou tirar uma soneca.", "Acabou o gás... me acorda no reset.", "Limite batido. Hora do cochilo."],
        .sleeping: ["Zzz...", "Zzz... só mais cinco minutinhos...", "Sonhando com tokens infinitos..."],
        .resetCompleted: ["ACORDEI! ESTAMOS DE VOLTA!", "Limite renovado! Bora, chefe!", "Reset feito! Energia total!", "Voltei com tudo, chefe!"],
        .weeklyNear: ["Chefe, o limite semanal tá chegando!", "Semana puxada, hein! {pct}% do semanal!", "Cuidado com o semanal, chefe!"],
        .disconnected: ["Perdi o sinal, chefe...", "Cadê a internet? Não consigo ver os limites.", "Desconectado... tentando de novo."],
        .authFailed: ["Chefe, minha credencial não funciona!", "Preciso que você abra o Claude Code pra renovar o login.", "Acesso negado! Me ajuda aí?"],
        .noData: ["Ainda não sei os limites, chefe.", "Sem dados por enquanto... configura uma conta?", "Tô esperando informações da conta."],
        .clicked: ["Oi! Tô aqui!", "Ei, isso faz cócegas!", "Precisa de algo, chefe?", "Clawd a seu dispor!"],
        .agentIdle: ["Chefe, \"{agent}\" terminou! Tá te esperando.", "Pronto! \"{agent}\" acabou o serviço.",
                     "Agente livre! Dá uma olhada em \"{agent}\".", "Missão cumprida em \"{agent}\", chefe!"],
        .agentWaiting: ["Chefe, \"{agent}\" tá esperando há {mins} min!", "Ô chefe, o agente parado há {mins} min... bora?",
                        "\"{agent}\" ainda tá esperando você. Já são {mins} min!"],
    ]

    static let zen: [SpeechCategory: [String]] = [
        .greeting: ["Olá. Respire fundo, vamos começar.", "Bem-vindo de volta."],
        .normal: ["Tudo em equilíbrio.", "O fluxo está sereno.", "Um passo de cada vez.", "Há limite de sobra. Aproveite com calma.",
                  "Código limpo, mente limpa."],
        .walking: ["Caminhar também é meditar.", "Passos leves pela ilha."],
        .working: ["Trabalho focado em andamento.", "Deixe o código fluir."],
        .concerned: ["Metade do caminho. Prossiga com atenção.", "Use seus prompts com intenção."],
        .usage80: ["Já usamos {pct}%. Hora de priorizar.", "O limite se aproxima. Escolha com cuidado."],
        .usage90: ["Restam {left}%. Cada prompt conta.", "Quase no limite. Respire."],
        .remaining20: ["Restam {left}%. Use com sabedoria."],
        .reset30min: ["Em {mins} minutos, um novo ciclo.", "O reset se aproxima."],
        .reset5min: ["{mins} minutos para renovar.", "Quase lá. Paciência."],
        .lowUsageResetSoon: ["Ainda há {left}% disponível e o reset vem em {mins} minutos. Talvez valha usar."],
        .limitReached: ["Limite atingido. Descanse também.", "Hora de uma pausa."],
        .sleeping: ["Zzz...", "Descansando..."],
        .resetCompleted: ["Novo ciclo. Energia renovada.", "Recomeçar é sempre bom."],
        .weeklyNear: ["O limite semanal pede atenção."],
        .disconnected: ["Sem conexão. Aguardemos."],
        .authFailed: ["A credencial precisa ser renovada no Claude Code."],
        .noData: ["Ainda sem dados. Tudo bem."],
        .clicked: ["Olá.", "Estou aqui."],
        .agentIdle: ["\"{agent}\" concluiu. Quando puder, revise.", "Um agente terminou seu trabalho."],
        .agentWaiting: ["\"{agent}\" aguarda há {mins} min, com paciência."],
    ]

    static let sarcastico: [SpeechCategory: [String]] = [
        .greeting: ["Ah, você voltou. Que surpresa.", "Mais um dia, mais tokens queimados."],
        .normal: ["Tudo ótimo. Por enquanto.", "Nada pegando fogo. Ainda.", "Limite sobrando? Que milagre.",
                  "Vou fingir que estou ocupado.", "Produtividade nível... razoável."],
        .walking: ["Alguém tem que se exercitar por aqui.", "Andando, já que você não anda."],
        .working: ["Ah sim, mais código. Que novidade.", "Trabalhando. Diferente de certas pessoas."],
        .concerned: ["Gastando rapidinho, hein?", "Metade foi. Parabéns, eu acho."],
        .usage80: ["{pct}%. Ótima gestão, chefe.", "80%? Quem diria."],
        .usage90: ["90%. Tá tentando bater recorde?", "Restam {left}%. Escolhe bem, hein."],
        .remaining20: ["Só {left}%. Que surpresa... só que não."],
        .reset30min: ["{mins} minutos pro reset. Sobrevive até lá?"],
        .reset5min: ["Cinco minutos. Dá pra esperar, né?"],
        .lowUsageResetSoon: ["Usou só {pct}% e vai resetar em {mins} min. Pagando assinatura pra quê, chefe?"],
        .limitReached: ["Pronto, acabou. Vou dormir.", "Parabéns, limite atingido."],
        .sleeping: ["Zzz... não me acorde.", "Zzz..."],
        .resetCompleted: ["Voltei. Tente não gastar tudo de novo.", "Limite renovado. Vamos ver quanto dura."],
        .weeklyNear: ["O semanal tá acabando. Clássico."],
        .disconnected: ["Sem internet. Ótimo."],
        .authFailed: ["Credencial inválida. Alguém esqueceu de logar."],
        .noData: ["Sem dados. Que emocionante."],
        .clicked: ["Pois não?", "Sim, eu existo."],
        .agentIdle: ["\"{agent}\" terminou. Ele trabalha mais que certas pessoas.", "Acabou. Vai lá ver, chefe."],
        .agentWaiting: ["\"{agent}\" esperando há {mins} min. Sem pressa, né?"],
    ]

    public static func fill(_ line: String, percentUsed: Int?, minutes: Int?, account: String?, agent: String? = nil) -> String {
        var s = line
        if let a = agent { s = s.replacingOccurrences(of: "{agent}", with: a.count > 40 ? String(a.prefix(38)) + "…" : a) }
        if let p = percentUsed {
            s = s.replacingOccurrences(of: "{pct}", with: "\(p)")
            s = s.replacingOccurrences(of: "{left}", with: "\(max(0, 100 - p))")
        }
        if let m = minutes { s = s.replacingOccurrences(of: "{mins}", with: "\(max(1, m))") }
        if let a = account { s = s.replacingOccurrences(of: "{account}", with: a) }
        return s
    }

    /// True when a line still has placeholders we could not fill.
    static func hasUnfilled(_ s: String) -> Bool { s.contains("{") }
}
