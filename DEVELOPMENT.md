# Claude Island — Development Log

_Última atualização: 2026-12-18_

## Ambiente

| Item | Valor |
|---|---|
| macOS | 26.5.2 (Apple Silicon, MacBook com notch) |
| Swift | 6.1.2 (modo de linguagem Swift 6, concorrência estrita) |
| Xcode | **não instalado** — apenas Command Line Tools (SDK macOS 15.5) |
| Build | Swift Package Manager + `Scripts/build_app.sh` (monta e assina o `.app`) |
| Testes | **Swift Testing** (`swift test`). XCTest não existe sem Xcode. |

## Como rodar

```bash
swift test                          # 49 testes
Scripts/build_app.sh release        # → build/Claude Island.app (assinatura ad-hoc)
open "build/Claude Island.app"
.build/debug/ClaudeIsland --self-test      # descoberta + 1 consulta real por conta, sem segredos
.build/debug/ClaudeIsland --snapshot DIR   # renderiza ilha (3 modos) + estados do Clawd + dashboard em PNG
.build/debug/ClaudeIsland --click-test     # cliques sintéticos nos botões da ilha → ~/Library/Logs/ClaudeIsland/island.log
```

## Status por fase

### Fase 1 — Foundation ✅
- Pacote SPM: `ClaudeIslandKit` (biblioteca, testável) + `ClaudeIsland` (executável fino).
- `IslandPanel` (NSPanel sem borda, não ativante, transparente, nível `mainMenu+3`, todas as Spaces).
- `NotchGeometry` usa `safeAreaInsets` + `auxiliaryTopLeft/RightArea` para medir o notch; telas sem notch usam a altura da barra de menus.
- Click-through: o painel ignora eventos do mouse fora do retângulo da ilha (monitor global de `mouseMoved`, que não exige permissão de Acessibilidade).
- 3 apresentações: **compacta**, **peek** (Clawd sai com mensagem) e **expandida**, com transição de mola. Colapsa ao sair o mouse ou ao clicar fora.
- Múltiplos monitores: reposiciona em `didChangeScreenParametersNotification`; preferência de tela nos Ajustes.

### Fase 2 — Clawd ✅
- `ClawdStateMachine` (pura, testada): 11 estados, humor derivado do uso real, regras (dormindo → só sai via `wakingUp`).
- `ClawdScene` (SpriteKit): animação por frames, caminhada com vira-lado, pulo, pânico correndo, notebook ao trabalhar, “z” subindo ao dormir, “!” no pânico.
- Sprites em pixel art gerados em código (`ClawdSprites`). **Arte autorizada pode substituí-los**: PNGs em `Resources/Clawd/<Estado>/` (copiados para o app) ou `~/Library/Application Support/ClaudeIsland/Clawd/<Estado>/`.
- Personalidade: `PhraseBook` com **139 falas** em 3 estilos (animado, zen, sarcástico); `SpeechEngine` com cooldown, frequência, prioridade, anti-repetição e mudo.

### Fase 3 — Accounts ✅
- Descoberta **somente leitura**: `~/.claude.json` (+ `~/.claude`), `$CLAUDE_CONFIG_DIR`, `~/.claude-*`, `~/.config/claude`, diretórios extras dos Ajustes, e `~/.config/claude/*.token` (fluxo `claude-<conta>` com arquivos `.token`).
- Keychain: itens do Claude Code são listados **só por atributos** (sem ler segredo). Nome do serviço: `Claude Code-credentials` (padrão) ou `…-<sha256(dir)[0..8]>` para `CLAUDE_CONFIG_DIR`.
- CRUD de contas, principal, ativar/desativar monitoramento, “Abrir Claude Code nesta conta”.
- Admin API keys guardadas no Keychain próprio (`dev.claudeisland.secrets`).

### Fase 4 — Usage ✅
- Providers independentes (ver abaixo), polling a cada 3 min (configurável), tick de 15 s para contagem regressiva e confirmação de reset.
- Histórico em SQLite (amostras, resets observados, eventos, uso de API por dia).

### Fase 5 — Experience ✅ (primeira versão)
- Alertas: 80%, 90%, 20% restante, 30 min / 5 min para reset, pouco uso + reset próximo, limite atingido, reset concluído, semanal próximo, desconectada, falha de autenticação. Deduplicação por ciclo (chave inclui o horário de reset), persistida entre reinícios.
- Alertas aparecem na ilha (peek) e como notificações nativas (opcional).
- Dashboard: Visão geral, Contas, Sessões, Histórico (Swift Charts), Ajustes, Clawd.
- Ícone do app: `Resources/AppIcon.png` se existir; senão um ícone gerado (Clawd no notebook sobre a ilha).

### Fase 6 — Testing 🟡
- 49 testes unitários/integração (lógica, parsers, SQLite, geometria, descoberta com HOME falso, AppModel com providers falsos).
- Teste real no Mac: `--self-test` contra a conta Team logada (sessão 15%, semanal 3%, horários de reset vindos do servidor).
- Verificação visual via `--snapshot` (a ilha renderiza a si mesma; o terminal não tem permissão de Gravação de Tela).
- **Falta**: testes de UI automatizados (sem Xcode/XCUITest), testes de desempenho formais, assinatura Developer ID + notarização.

## Providers

| Provider | Fonte | Status | Custo |
|---|---|---|---|
| `ClaudeSubscriptionProvider` | `GET api.anthropic.com/api/oauth/usage` com o token OAuth do Claude Code | ⚠️ **Não documentado** — mesmo endpoint da tela `/usage` do Claude Code | Grátis |
| `ClaudeRateLimitHeaderProvider` | Headers `anthropic-ratelimit-unified-{5h,7d}-{utilization,reset}` de uma chamada mínima a `/v1/messages` (Haiku, 1 token) | ⚠️ **Não documentado** — técnica de um fluxo zsh de múltiplas contas | Consome um pouquinho da cota; cache ≥ 60 s |
| `RoutingSubscriptionProvider` | Login do Claude Code → endpoint de uso; se ele mudar de formato → headers. Arquivo `.token` → headers. | — | — |
| `ClaudeAPIProvider` | Usage & Cost Analytics API (beta, documentada): `/v1/organizations/analytics/usage` e `/cost` | Oficial | Grátis; exige Admin API key |
| `ClaudeAccountDiscoveryProvider` | Arquivos locais + atributos do Keychain | Somente leitura | — |

Regras: assinatura e API nunca se misturam; sem dados → “indisponível”; nada é simulado; horário de reset só se o provider informar; sempre mostra “Atualizado há…”.

## Decisões arquiteturais

1. **SPM em vez de projeto Xcode** — Xcode não está instalado. O `.app` é montado por script (Info.plist com `LSUIElement`, ícone via `iconutil`, `codesign` ad-hoc).
2. **Swift Testing em vez de XCTest** — XCTest não vem nas Command Line Tools.
3. **Token do Claude Code nunca é renovado por nós.** Renovar giraria o refresh token e poderia deslogar o Claude Code. Token expirado → estado “Token expirado — abra o Claude Code”.
4. **Leitura do Keychain via `/usr/bin/security`** — a mesma ferramenta que o Claude Code usa para gravar o item, então a ACL já confia nela e o usuário não recebe um prompt a cada consulta.
5. **Painel fixo + click-through** em vez de redimensionar a janela: as animações ficam 100% no SwiftUI (sem “pulos” de janela) e o resto da tela continua clicável.
6. **Uma única cena SpriteKit** compartilhada entre os modos da ilha; o stage muda de posição/tamanho com a animação. A página do Clawd usa uma cena própria (uma `SKScene` só pode estar em uma view).
7. **Fundo preto puro na ilha** para se fundir com o notch; vidro/material nativo no dashboard. (Os APIs de Liquid Glass do macOS 26 exigem o SDK 26, indisponível nas CLT atuais — usamos `NSVisualEffectView`/materiais.)
8. **Fluxo zsh de múltiplas contas reimplementado em Swift** (sem depender de zsh/jq): mesma convenção de arquivos `.token`, mesmos headers. “Abrir Claude nesta conta” gera um `.command` que lê o arquivo `.token` em tempo de execução — o token nunca passa pelo processo do app.

## Problemas encontrados

- **Crash no app empacotado** ao pedir permissão de notificação: closure de callback inferida como `@MainActor` executada em fila de fundo → trap do runtime do Swift 6. Corrigido usando a API `async`. Só aparecia no `.app` (fora do bundle as notificações ficam desligadas) — encontrado rodando o bundle de verdade.
- **Bug de ponto flutuante nos limites**: `1 - 0.8 = 0.1999…` deixava “exatamente 80%” vermelho. Corrigido com epsilon; coberto por teste.
- Fontes `SFProRounded-*` não existem para `SKLabelNode`; trocado pelo nome real da fonte do sistema.
- `screencapture` sem permissão de Gravação de Tela no terminal → criado modo `--snapshot` para inspeção visual.

- **Ilha abaixo do notch** (relatado pelo usuário): a janela ficava em Y=33 (abaixo da barra de menus) e na camada 3. Causas: `isFloatingPanel = true` reseta `level` para `.floating`, e o AppKit restringe janelas fora da área da barra de menus. Corrigido definindo `level` depois de `isFloatingPanel` e sobrescrevendo `constrainFrameRect`. Verificado via `CGWindowListCopyWindowInfo` (Y=0, camada 27) + teste de regressão.

- **Abertura “grosseira”** (feedback): molas criticamente amortecidas (abre 0.62 s, fecha 0.5 s, sem quique), conteúdo entra com fade + blur + leve escala *depois* da forma crescer e sai rápido antes dela encolher, Clawd some/reaparece durante a transformação, sombra em camadas e leve “respiro” no hover. Verificado quadro a quadro via `--snapshot`.
- **Clique na ilha não abria** (relatado): o click-through dependia só de monitores globais de `mouseMoved`, que podem não chegar sobre a barra de menus → o painel continuava ignorando o mouse e o clique ia para a barra. Agora: polling do cursor a 10 Hz + clique tratado no AppKit (monitor local de `leftMouseDown`) além do gesto SwiftUI. Diagnóstico em `~/Library/Logs/ClaudeIsland/island.log` (sem segredos).

- **Botões da ilha expandida não respondiam** (relatado): o diagnóstico mostrou cliques chegando à janela mas nenhum ao SwiftUI — um painel que nunca vira *key* consome todo clique como “first mouse”. O painel passou a poder virar key só enquanto expandido (`allowsKey`), mas isso **não** era a causa. Causa raiz: no `IslandView`, o toque do Clawd (`contentShape` + `onTapGesture`) vinha *depois* de `.position(...)`, que expande a view para a ilha inteira — o toque do Clawd cobria tudo e engolia os cliques dos botões. Corrigido aplicando o alvo de toque antes de `.position`. Diagnóstico com `--click-test` / `--click-test-min` (cliques sintéticos dentro do processo, sem Acessibilidade): os 3 botões confirmados.

## Agentes (Claude Code) na ilha

- Sessões lidas de `<configDir>/sessions/<pid>.json` a cada 3 s; `statusUpdatedAt` dá o “há quanto tempo” no estado (`busy`/`shell` = trabalhando, `idle` = esperando).
- Título: registro `ai-title` (ou `custom-title`) do transcript `projects/<cwd codificado>/<sessionId>.jsonl`, lendo só os últimos 384 KB e com cache por tamanho; `last-prompt` vira tooltip.
- `AgentActivityTracker` (puro, testado): alerta **Agente terminou** só em transições observadas trabalhando → ocioso (com tempo de trabalho) e lembretes **Esperando há N min** (5/15 por padrão, configurável). Agentes já ociosos ao abrir o app não geram alerta.
- UI: bolinhas por agente no modo compacto (laranja pulsando / verde), seção “Agentes” na ilha expandida com contador ao vivo, falas novas do Clawd, colunas novas na página Sessões.

## Ações de sessão, sistema e percentual

- **Abrir / Encerrar sessão** (ilha: botões ao passar o mouse, encerrar com 2º clique “Encerrar?”; dashboard: coluna Ações com confirmação). Abrir sobe a árvore de processos até o app de terminal (Warp, Terminal, iTerm, editores) e o ativa; no Terminal/iTerm2 também seleciona a aba pela TTY (AppleScript, entitlement `automation.apple-events`). Encerrar envia SIGTERM (e oferece SIGKILL se não fechar em 3 s), só se o PID ainda pertencer a um processo `claude` (proteção contra reuso de PID). O histórico continua salvo (`claude --resume`).
- **“Parar” (interromper o turno sem fechar) não foi implementado**: o Claude Code não expõe isso para outros processos (o socket de peer anuncia só `notify_idle`, `reply_across_default_dirs`, `artifact_yield`) e o efeito de SIGINT externo não pôde ser verificado com segurança — um botão que na prática encerrasse a sessão seria enganoso.
- **Card de sistema** na ilha expandida (pedido do usuário, amplia o escopo original da V1): RAM usada/total, CPU e memória residente das sessões do Claude Code. Amostragem a cada 2,5 s só enquanto a ilha está aberta.
- **Percentual compacto = usado** (igual ao `/usage` do Claude). Antes mostrava o restante (37% quando o uso era 63%), o que confundia. Opção em Ajustes para voltar ao restante.
- **HTTP 429 no endpoint de uso** agora cai para o provider de headers; falhas de autenticação não caem (esconderiam o problema real).
- Self-test travava (MainActor chamado com a thread principal bloqueada) — corrigido.

## Open source

- Licença MIT (`LICENSE`), `README.md` com aviso de não afiliação à Anthropic, `CONTRIBUTING.md`, `SECURITY.md` (reporte privado via GitHub Security Advisories), templates de issue/PR e CI no GitHub Actions (`macos-15`: build, testes e `.app` como artefato). Workflow `Release`: tag `v*` → testes → `.app` → `.zip` + SHA256 em GitHub Releases (arm64; app assinado ad-hoc, sem notarização — instruções de `xattr` nas notas). Modo `--demo` (dados fictícios, banco em memória) gera os prints de `docs/screenshots/`.

## Easter egg 🥚

- Agradecimento ao Lucas Tomaz, dev que ajudou com o fluxo de múltiplas contas (`.token`) e os headers de rate limit. Na primeira execução num Mac em que o nome do usuário do macOS ou o nome da conta Claude contém a palavra “Lucas”, o Clawd comemora com “É o vibe codas, pai! 🎉” (3 vezes, ~40 s de intervalo) e nunca mais (`settings.easterEggShown`). `--easter-egg` força a cena.
- **CI**: `build_app.sh` falhava (exit 128) em checkout raso sem tags — `git describe` + `pipefail`. Corrigido com `|| true` e verificado num clone `--depth 1 --no-tags`.

## Próximas tarefas

- [ ] Usar o logo oficial: salvar como `Resources/AppIcon.png` (1024×1024) e rodar o build.
- [ ] Arte autorizada do Clawd em `Resources/Clawd/<Estado>/*.png` (se disponível).
- [ ] Testar interação real com mouse (hover, clique, colapso) em monitor externo sem notch.
- [ ] Mapear sessões abertas via `claude-<conta>` para a conta correta (hoje aparecem como “não identificada”).
- [ ] Assinatura Developer ID + notarização; instalar em /Applications (necessário para “Abrir ao iniciar sessão”).
- [ ] Instalar Xcode para testes de UI (XCUITest) e Instruments (perf/energia).
- [ ] Localização en-US.
