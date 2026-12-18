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
    public static func lines(_ c: SpeechCategory, style: PersonalityStyle, portuguese: Bool? = nil) -> [String] {
        // Portuguese (pt-BR) lines are the originals; English is the default.
        let pt = portuguese ?? L10n.isPortuguese
        let base = pt ? animadoPT : animado
        switch style {
        case .animado: return base[c] ?? []
        case .zen: return (pt ? zenPT : zen)[c] ?? base[c] ?? []
        case .sarcastico: return (pt ? sarcasticoPT : sarcastico)[c] ?? base[c] ?? []
        }
    }

    public static var totalLineCount: Int {
        [animado, zen, sarcastico].reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } }
    }

    static let animado: [SpeechCategory: [String]] = [
        .greeting: ["Hey, boss! Clawd's in the house!", "Good to see you, boss! Ready to code?", "I'm here! I'll keep an eye on the limits."],
        .normal: ["Everything's under control, boss!", "We're on fire today!", "Gonna go for a little stroll.", "Plenty of limit left, go wild!",
                  "I've got my eye on everything around here.", "What a gorgeous day to refactor!", "Smooth session, boss.", "No alarms so far!",
                  "Need anything? Just holler!", "Another commit? I'm all for it!"],
        .walking: ["Stretching my little legs...", "Island patrol in progress!", "Left, right, left, right..."],
        .working: ["Leave it to me, I'm compiling!", "Typing at full speed!", "Claude Code's hard at work, huh!", "Beep boop, processing..."],
        .concerned: ["Hmm, we've burned through quite a bit...", "Easy does it, boss.", "Half the limit's already gone, huh!", "I'm keeping an eye on this usage..."],
        .usage80: ["Boss, we're getting close to the limit!", "80%! Time to prioritize, boss!", "We're running on fumes, boss!", "We've used {pct}% of the session, careful!"],
        .usage90: ["LAST CHANCE, BOSS!", "90%! Keep it together!", "Only {left}% left! Pick your next prompt wisely!", "RED ALERT! {pct}% used!"],
        .remaining20: ["Only {left}% left, boss!", "It's running out, boss! Save some!", "Last scraps of limit, use them wisely!"],
        .reset30min: ["Boss, the session resets soon!", "{mins} minutes until the reset!", "Half an hour and we're fresh again!"],
        .reset5min: ["HOLD ON! ALMOST THERE!", "{mins} tiny minutes until the reset!", "Countdown! Almost there!"],
        .lowUsageResetSoon: ["Boss, you've only used {pct}% of this session and it resets in {mins} minutes! LET'S PUT IT TO WORK, CRANK IT TO ULTRA!",
                             "Only {pct}% used and the reset is coming! Let's make the most of it, boss!", "Limit to spare and the clock is ticking! Send me a task!"],
        .limitReached: ["I can't go on, boss...", "Gonna take a nap.", "Out of gas... wake me up at the reset.", "Limit hit. Nap time."],
        .sleeping: ["Zzz...", "Zzz... just five more minutes...", "Dreaming of infinite tokens..."],
        .resetCompleted: ["I'M AWAKE! WE'RE BACK!", "Limit refreshed! Let's go, boss!", "Reset done! Full power!", "I'm back and better than ever, boss!"],
        .weeklyNear: ["Boss, the weekly limit is creeping up!", "Rough week, huh! {pct}% of the weekly!", "Careful with the weekly, boss!"],
        .disconnected: ["I lost the signal, boss...", "Where'd the internet go? I can't see the limits.", "Disconnected... trying again."],
        .authFailed: ["Boss, my credentials aren't working!", "I need you to open Claude Code to refresh the login.", "Access denied! Give me a hand?"],
        .noData: ["I don't know the limits yet, boss.", "No data for now... set up an account?", "Waiting on account info."],
        .clicked: ["Hi! I'm here!", "Hey, that tickles!", "Need something, boss?", "Clawd at your service!"],
        .agentIdle: ["Boss, \"{agent}\" is done! It's waiting for you.", "Done! \"{agent}\" finished the job.",
                     "Agent's free! Go check on \"{agent}\".", "Mission accomplished in \"{agent}\", boss!"],
        .agentWaiting: ["Boss, \"{agent}\" has been waiting {mins} min!", "Hey boss, the agent's been sitting there {mins} min... shall we?",
                        "\"{agent}\" is still waiting on you. It's been {mins} min!"],
    ]

    static let zen: [SpeechCategory: [String]] = [
        .greeting: ["Hello. Take a deep breath, let's begin.", "Welcome back."],
        .normal: ["All is in balance.", "The flow is serene.", "One step at a time.", "There is plenty of limit left. Enjoy it calmly.",
                  "Clean code, clear mind."],
        .walking: ["Walking is meditation too.", "Light steps across the island."],
        .working: ["Focused work in progress.", "Let the code flow."],
        .concerned: ["Halfway there. Proceed mindfully.", "Use your prompts with intention."],
        .usage80: ["We've used {pct}%. Time to prioritize.", "The limit draws near. Choose carefully."],
        .usage90: ["{left}% remains. Every prompt counts.", "Almost at the limit. Breathe."],
        .remaining20: ["{left}% remains. Use it wisely."],
        .reset30min: ["In {mins} minutes, a new cycle.", "The reset approaches."],
        .reset5min: ["{mins} minutes until renewal.", "Almost there. Patience."],
        .lowUsageResetSoon: ["{left}% is still available and the reset comes in {mins} minutes. Perhaps it's worth using."],
        .limitReached: ["Limit reached. Rest as well.", "Time for a pause."],
        .sleeping: ["Zzz...", "Resting..."],
        .resetCompleted: ["A new cycle. Energy renewed.", "Starting over is always good."],
        .weeklyNear: ["The weekly limit asks for attention."],
        .disconnected: ["No connection. Let us wait."],
        .authFailed: ["The credentials need to be renewed in Claude Code."],
        .noData: ["No data yet. That's alright."],
        .clicked: ["Hello.", "I am here."],
        .agentIdle: ["\"{agent}\" is complete. Review it when you can.", "An agent has finished its work."],
        .agentWaiting: ["\"{agent}\" has been waiting {mins} min, patiently."],
    ]

    static let sarcastico: [SpeechCategory: [String]] = [
        .greeting: ["Oh, you're back. What a surprise.", "Another day, more tokens up in smoke."],
        .normal: ["Everything's great. For now.", "Nothing's on fire. Yet.", "Limit to spare? It's a miracle.",
                  "I'll pretend I'm busy.", "Productivity level... adequate."],
        .walking: ["Someone around here has to exercise.", "Walking, since you clearly don't."],
        .working: ["Oh yes, more code. How novel.", "Working. Unlike certain people."],
        .concerned: ["Burning through it fast, huh?", "Half gone. Congrats, I guess."],
        .usage80: ["{pct}%. Stellar management, boss.", "80%? Who could've guessed."],
        .usage90: ["90%. Going for a record?", "{left}% left. Choose wisely, huh."],
        .remaining20: ["Only {left}%. What a shock... not."],
        .reset30min: ["{mins} minutes to the reset. Think you'll survive?"],
        .reset5min: ["Five minutes. You can wait that long, right?"],
        .lowUsageResetSoon: ["Used only {pct}% and it resets in {mins} min. What are you paying for, boss?"],
        .limitReached: ["That's it, it's over. Going to sleep.", "Congrats, limit reached."],
        .sleeping: ["Zzz... don't wake me.", "Zzz..."],
        .resetCompleted: ["I'm back. Try not to blow it all again.", "Limit refreshed. Let's see how long it lasts."],
        .weeklyNear: ["The weekly is running out. Classic."],
        .disconnected: ["No internet. Wonderful."],
        .authFailed: ["Invalid credentials. Somebody forgot to log in."],
        .noData: ["No data. How thrilling."],
        .clicked: ["Yes?", "Yes, I exist."],
        .agentIdle: ["\"{agent}\" is done. It works harder than certain people.", "It's done. Go take a look, boss."],
        .agentWaiting: ["\"{agent}\" has been waiting {mins} min. No rush, right?"],
    ]

    // MARK: pt-BR

    static let animadoPT: [SpeechCategory: [String]] = [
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

    static let zenPT: [SpeechCategory: [String]] = [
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

    static let sarcasticoPT: [SpeechCategory: [String]] = [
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
