# Política de segurança

O Claude Island lê credenciais locais do Claude Code (OAuth no Keychain, arquivos `.token`) e guarda Admin API keys no Keychain. Por isso, levamos vulnerabilidades a sério.

## Como reportar

**Não abra uma issue pública** para vulnerabilidades.

Use o recurso [Report a vulnerability](https://github.com/Josealbertonp/claude-island/security/advisories/new) do GitHub (Security Advisories privados) e inclua:

- uma descrição do problema e do impacto;
- os passos para reproduzir;
- a versão do app e do macOS.

Você deve receber uma resposta em até 7 dias.

## Escopo

Interessam especialmente:

- vazamento de tokens ou API keys (logs, UI, arquivos, rede);
- escrita ou alteração não intencional em arquivos do Claude Code;
- execução de comandos não intencional, por exemplo nas ações "Abrir" e "Encerrar" de sessões ou nos scripts `.command` gerados;
- envio de dados para serviços que não sejam `api.anthropic.com`.

## Garantias de design

- Os tokens são lidos só no momento da consulta e nunca são copiados, registrados em log nem renovados.
- "Encerrar sessão" só envia sinal se o PID ainda pertencer a um processo `claude`, o que protege contra reuso de PID.
- Não há telemetria. O app só se comunica com `api.anthropic.com`.
