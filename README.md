# Claude Island

> Uma ilha nativa no notch do seu MacBook para acompanhar contas e agentes do Claude, com o Clawd morando lá dentro.
>
> *A native macOS notch island for Claude usage limits and Claude Code agents. Portuguese-first; English summary below.*

[![CI](https://github.com/Josealbertonp/claude-island/actions/workflows/ci.yml/badge.svg)](https://github.com/Josealbertonp/claude-island/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Claude Island é um app **100% nativo** (Swift 6, SwiftUI, AppKit e SpriteKit, sem Electron) que transforma a região do notch numa ilha interativa:

- **Limites de uso:** sessão de 5h e limite semanal de várias contas (Pro, Max, Team, Enterprise), com contagem regressiva para o reset.
- **Agentes do Claude Code:** lista ao vivo com o título de cada conversa e há quanto tempo cada um está trabalhando ou esperando, alerta quando um agente termina, e atalhos para abrir ou encerrar a sessão.
- **Clawd:** mascote em pixel art que reage ao consumo real. Trabalha no notebook, se preocupa, entra em pânico, dorme quando o limite acaba e acorda no reset, com mais de 150 falas em 3 personalidades.
- **Sistema:** RAM, CPU e memória usada pelas sessões do Claude Code.
- **Dashboard:** contas, sessões, histórico com gráficos, alertas e ajustes.

## Capturas de tela

<p align="center">
  <img src="docs/screenshots/island-compact.png" alt="Ilha compacta no notch: Clawd, agentes e uso da sessão" width="720"><br>
  <em>Modo compacto: o Clawd, uma bolinha por agente (laranja = trabalhando, verde = esperando) e o uso da sessão.</em>
</p>

<p align="center">
  <img src="docs/screenshots/island-expanded.png" alt="Ilha expandida com contas, agentes e sistema" width="720"><br>
  <em>Ilha expandida: limites de cada conta, agentes ao vivo, RAM e CPU.</em>
</p>

<p align="center">
  <img src="docs/screenshots/island-agent-done.png" alt="Alerta de agente que terminou" width="720"><br>
  <em>O Clawd avisa quando um agente termina e fica esperando você.</em>
</p>

| Dashboard | Sessões |
|---|---|
| ![Dashboard](docs/screenshots/dashboard.png) | ![Sessões](docs/screenshots/sessions.png) |

<sub>Capturas geradas com dados fictícios: `ClaudeIsland --demo --snapshot <pasta>`.</sub>

## Download

Baixe a versão mais recente em **[Releases](https://github.com/Josealbertonp/claude-island/releases/latest)**: descompacte o `.zip` e arraste o **Claude Island.app** para **Aplicativos**.

> O app ainda não é notarizado pela Apple, então o macOS bloqueia a primeira abertura. Para liberar, rode
> `xattr -dr com.apple.quarantine "/Applications/Claude Island.app"`
> ou abra **Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim**.

Requer Apple Silicon (todos os MacBooks com notch são Apple Silicon).

## Requisitos

- macOS 14 Sonoma ou mais recente (pensado para MacBooks com notch, mas também funciona em telas sem notch)
- Swift 6 (as Command Line Tools bastam; Xcode é opcional)
- Claude Code instalado e logado, para monitorar assinaturas e agentes

## Compilar a partir do código

```bash
git clone https://github.com/Josealbertonp/claude-island.git
cd claude-island
swift test                       # roda a suíte de testes
Scripts/build_app.sh release     # gera build/Claude Island.app
open "build/Claude Island.app"
```

O app é assinado localmente (ad-hoc). Para usar em outros Macs, assine com uma identidade Developer ID e faça a notarização.

### Ícone e arte do Clawd

- `Resources/AppIcon.png` (1024×1024), se existir, vira o ícone do app. Sem ele, um ícone é gerado no build.
- PNGs em `Resources/Clawd/<Estado>/` (por exemplo `Idle/`, `Walking/`) substituem os sprites desenhados em código.

## Como funciona

| Dado | Fonte | Observação |
|---|---|---|
| Uso da assinatura (5h / 7d) | `GET api.anthropic.com/api/oauth/usage` com o login do Claude Code | **Não documentado.** É o mesmo endpoint da tela `/usage` do Claude Code e pode mudar |
| Plano B / contas `.token` | Headers `anthropic-ratelimit-unified-*` de uma chamada mínima ao Haiku | **Não documentado.** Consome uma fração mínima da cota |
| Uso da API (tokens e custo) | [Usage & Cost Analytics API](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api) | Oficial; exige Admin API key |
| Agentes | `~/.claude/sessions/*.json` + título `ai-title` do histórico | Somente leitura |

Quando não há dado, o app mostra "indisponível". Nada é simulado, e horários de reset nunca são inventados. Detalhes de arquitetura, decisões e roadmap estão em [DEVELOPMENT.md](DEVELOPMENT.md).

### Permissões opcionais

| Permissão | Para quê |
|---|---|
| Notificações | Alertas nativos do macOS |
| Automação (Terminal/iTerm) | Selecionar a aba exata ao clicar em "Abrir" numa sessão |
| Acessibilidade | Selecionar a aba em terminais sem AppleScript (Warp, Ghostty…) |

## Privacidade e segurança

- **Leitura apenas:** nenhum arquivo do Claude Code é alterado.
- **Tokens:** são lidos do Keychain somente no momento da consulta. Não são copiados, salvos nem registrados em log, e nunca são renovados pelo app.
- **Admin API keys:** ficam no Keychain do macOS.
- **Dados locais:** todo o histórico fica num SQLite local em `~/Library/Application Support/ClaudeIsland/`. Não há telemetria.

Para reportar uma vulnerabilidade, veja [SECURITY.md](SECURITY.md).

## Contribuindo

Contribuições são bem-vindas. Leia o [CONTRIBUTING.md](CONTRIBUTING.md).

## Aviso

Claude Island é um projeto **independente e não oficial**. Não é afiliado, endossado nem patrocinado pela Anthropic. "Claude", "Claude Code" e o personagem Clawd são marcas da Anthropic, PBC, usadas aqui apenas para identificar os serviços com os quais o app se integra. O app usa endpoints não documentados que podem mudar ou deixar de funcionar a qualquer momento.

---

### English summary

Claude Island is a native macOS app (Swift 6, SwiftUI, AppKit, SpriteKit) that turns the MacBook notch into an interactive island. It shows Claude subscription limits (5-hour session and weekly) across multiple accounts, live Claude Code agents with idle alerts and open/stop actions, and Clawd, an animated pixel mascot that reacts to real usage. It is read-only toward Claude Code files, never logs or refreshes tokens, and has no telemetry. Build it with `Scripts/build_app.sh release`. It is an unofficial, community project and is not affiliated with Anthropic. Licensed under MIT.
