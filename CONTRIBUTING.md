# Contribuindo com o Claude Island

Obrigado pelo interesse! Este guia explica como preparar o ambiente e enviar mudanças.

## Ambiente

```bash
swift build                      # compila
swift test                       # roda os testes (Swift Testing)
Scripts/build_app.sh debug       # gera o .app para testar no Mac
```

Ferramentas de diagnóstico do próprio app:

```bash
.build/debug/ClaudeIsland --self-test       # descoberta de contas e sessões + 1 consulta real, sem imprimir segredos
.build/debug/ClaudeIsland --snapshot DIR    # renderiza a ilha (todos os modos), o Clawd e o dashboard em PNG
.build/debug/ClaudeIsland --demo            # dados fictícios (para prints e apresentações)
.build/debug/ClaudeIsland --click-test      # cliques sintéticos nos botões da ilha (log em ~/Library/Logs/ClaudeIsland/)
```

## Publicar uma versão

```bash
git tag v0.2.0 && git push origin v0.2.0
```

O workflow `Release` testa, compila, empacota (`.zip` + `SHA256SUMS.txt`) e publica em GitHub Releases.

## Estrutura

- `Sources/ClaudeIslandKit/Core`: modelos, protocolos e rede
- `Sources/ClaudeIslandKit/Services`: providers (Claude, descoberta, notificações, sistema)
- `Sources/ClaudeIslandKit/Infrastructure`: Keychain, SQLite e gerenciamento de janelas
- `Sources/ClaudeIslandKit/Features`: telas (ilha, dashboard, Clawd, ajustes…)
- `Tests/ClaudeIslandKitTests`: testes

Detalhes de arquitetura e decisões estão em [DEVELOPMENT.md](DEVELOPMENT.md).

## Regras do projeto

1. **Nunca registre segredos.** Tokens, API keys e headers `Authorization` não vão para logs, erros nem UI. Use `Log.redact` se houver dúvida.
2. **Leitura apenas** nos arquivos do Claude Code. Nada de escrever em `~/.claude`, nem renovar ou alterar credenciais.
3. **Nada de dados simulados.** Sem dados, mostre "indisponível". Não invente horários de reset.
4. **Endpoints não documentados ficam isolados** em providers próprios, com tratamento de erro e documentação.
5. **Assinatura ≠ API.** Limites de assinatura e consumo da API não se misturam.
6. **Swift 6 com concorrência estrita**, sem warnings novos.
7. **Testes:** toda regra de negócio nova precisa de testes (alertas, falas, máquina de estados, parsers…).

## Pull requests

- Abra uma issue antes de mudanças grandes.
- Mantenha os PRs pequenos e com uma descrição clara do que mudou e de como testar.
- Rode `swift test` antes de enviar. A CI roda build e testes em macOS.
- Para mudanças visuais, inclua capturas (o `--snapshot` ajuda).
- Textos da interface e as falas do Clawd são em português do Brasil. Traduções são bem-vindas.

Ao contribuir, você concorda que sua contribuição será licenciada sob a [licença MIT](LICENSE).
