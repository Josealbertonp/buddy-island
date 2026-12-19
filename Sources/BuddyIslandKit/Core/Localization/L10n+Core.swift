// pt-BR translations for models and services (Core/*, Services/*).
extension L10n {
    static let ptCore: [String: String] = [
        "Waiting for Claude Code: limits appear after its next reply.": "Aguardando o Claude Code: os limites aparecem depois da próxima resposta.",
        "Connect Buddy Island to Claude Code in Settings to read your limits.": "Conecte o Buddy Island ao Claude Code nos Ajustes para ver seus limites.",
        "Cursor doesn't keep usage limits on your Mac, so only its agents are shown.": "O Cursor não guarda limites de uso no seu Mac, então só os agentes dele aparecem.",
        "Limits of .token accounts can't be read within Anthropic's terms.": "Os limites de contas .token não podem ser lidos dentro dos termos da Anthropic.",
        "Needs your input": "Precisa de você",
        "Local session files": "Arquivos de sessão locais",
        "No Codex rate-limit data yet — use Codex once with your ChatGPT plan.": "Ainda sem dados de limite do Codex — use o Codex uma vez com seu plano do ChatGPT.",
        "Couldn't check for updates.": "Não foi possível verificar atualizações.",
        "Update failed. Opening the release page…": "A atualização falhou. Abrindo a página da versão…",
        // AlertKind.displayName
        "80% used": "80% de consumo",
        "90% used": "90% de consumo",
        "20% left": "20% restante",
        "30 min to reset": "30 min para o reset",
        "5 min to reset": "5 min para o reset",
        "Low usage, reset soon": "Pouco uso e reset próximo",
        "Limit reached": "Limite atingido",
        "Limit reset": "Reset concluído",
        "Weekly limit close": "Limite semanal próximo",
        "Account disconnected": "Conta desconectada",
        "Authentication failed": "Falha de autenticação",
        "Agent finished (idle)": "Agente terminou (ficou ocioso)",
        "Agent waiting a while": "Agente esperando há um tempo",

        // AccountKind / AuthMethod / ConnectionStatus
        "Unknown": "Desconhecido",
        "Claude Code OAuth": "OAuth do Claude Code",
        ".token file (setup-token)": "Arquivo .token (setup-token)",
        "No credential": "Sem credencial",
        "Waiting": "Aguardando",
        "Connected": "Conectada",
        "Refreshing": "Atualizando",
        "Token expired": "Token expirado",
        "Disconnected": "Desconectada",
        "Rate limited": "Limite de consultas",
        "Unavailable": "Indisponível",
        "Monitoring off": "Monitoramento desativado",

        // UsageWindowKind / UsageLevel
        "Session (5h)": "Sessão (5h)",
        "Weekly": "Semanal",
        "Weekly %@": "Semanal %@",
        "Healthy": "Tranquilo",
        "Heads up": "Atenção",
        "Critical": "Crítico",

        // AppSettings enums
        "Never": "Nunca",
        "Rarely": "Raramente",
        "Normal": "Normal",
        "Chatty": "Tagarela",
        "Cheerful": "Animado",
        "Zen": "Zen",
        "Sarcastic": "Sarcástico",
        "Automatic (notch first)": "Automático (notch primeiro)",
        "MacBook display": "Tela do MacBook",
        "Main display": "Tela principal",

        // ClaudeSession
        "Working": "Trabalhando",
        "Idle": "Ocioso",
        "Session %@": "Sessão %@",

        // ProviderError
        "No credential found for this account.": "Nenhuma credencial encontrada para esta conta.",
        "The OAuth token has expired. Open Claude Code to renew it.": "O token OAuth expirou. Abra o Claude Code para renová-lo.",
        "Credential rejected by the server.": "Credencial recusada pelo servidor.",
        "Too many requests; retrying later.": "Muitas consultas; tentando novamente mais tarde.",
        "Network error: %@": "Erro de rede: %@",
        "Unexpected server response (HTTP %@).": "Resposta inesperada do servidor (HTTP %@).",
        "Unknown response format: %@": "Formato de resposta desconhecido: %@",
        "This account type does not provide this data.": "Este tipo de conta não oferece esse dado.",

        // AlertEngine
        "Limit reached — %@": "Limite atingido — %@",
        "%@: %@ limit reached.": "%@: limite %@ atingido.",
        "90% of session used": "90% da sessão usada",
        "%@ has already used %@% of the session.": "%@ já usou %@% da sessão.",
        "80% of session used": "80% da sessão usada",
        "%@ is at %@% of the session.": "%@ está em %@% da sessão.",
        "%@% of session left": "Restam %@% da sessão",
        "%@: little limit left.": "%@: pouco limite restante.",
        "Session resets in %@ min": "Sessão reseta em %@ min",
        "%@: the session limit renews in a moment.": "%@: o limite da sessão renova em instantes.",
        "Session barely used": "Sessão quase sem uso",
        "%@ used only %@% and the session resets in %@ min.": "%@ usou só %@% e a sessão reseta em %@ min.",
        "%@: session reset approaching.": "%@: reset da sessão se aproximando.",
        "Weekly limit at %@%": "Limite semanal em %@%",
        "%@ is close to the weekly limit.": "%@ está perto do limite semanal.",
        "Limit reset — %@": "Limite renovado — %@",
        "%@: %@ has reset. All clear!": "%@: %@ resetou. Tudo liberado!",
        "%@: the Claude Code token has expired. Open Claude Code to renew it.": "%@: o token do Claude Code expirou. Abra o Claude Code para renovar.",
        "%@: credential rejected by the server.": "%@: credencial recusada pelo servidor.",
        "%@: could not fetch usage.": "%@: não foi possível consultar o uso.",
        " Resets in %@.": " Reset em %@.",

        // NotificationService
        "Could not change launch at login: %@. Move the app to /Applications and try again.": "Não foi possível alterar a inicialização automática: %@. Mova o app para /Applications e tente de novo.",

        // AppModel (agent + test alerts)
        " after %@ of work": " após %@ de trabalho",
        "Agent finished": "Agente terminou",
        "%@ — done%@. Waiting for you.": "%@ — pronto%@. Esperando você.",
        "Waiting for %@ min": "Esperando há %@ min",
        "%@ is sitting idle waiting for you.": "%@ está parado esperando você.",
        "Test: %@": "Teste: %@",
        "Test alert triggered manually.": "Alerta de teste disparado manualmente.",
        "Test agent": "Agente de teste",

        // SessionActions
        "%@ opened — the session is in the “%@” tab": "%@ aberto — a sessão está na aba “%@”",
        ". Click here to let me switch tabs for you.": ". Clique aqui para eu trocar de aba sozinho.",
        "Couldn't find this session's terminal.": "Não encontrei o terminal desta sessão.",
        "PID %@ now belongs to “%@”, not Claude Code.": "O PID %@ agora pertence a “%@”, não ao Claude Code.",
        "Failed to send signal (errno %@).": "Falha ao enviar sinal (errno %@).",
    ]
}
