# Sessão de 28/12/2026: configuração inicial do projeto

Resumo para retomar o trabalho. As regras e os comandos vigentes estão no [CLAUDE.md](../../CLAUDE.md); se houver divergência, vale o CLAUDE.md.

## Situação ao final

- A `main` está no commit `54dab03` (merge do PR #1), com o CI verde.
- O projeto tem só a base da arquitetura Apex. Ainda não há funcionalidade de negócio.
- As classes base foram validadas na `devorg` com dry-run (3 de 3 testes passaram), mas **ainda não foram publicadas** nela.

## Decisões tomadas

| Tema          | Decisão                                                                                                 |
| ------------- | ------------------------------------------------------------------------------------------------------- |
| Versão da API | A mais recente: 68.0 (Winter '27)                                                                       |
| Triggers      | Handler próprio e simples, sem framework externo                                                        |
| Camadas       | Services e selectors simples, com interfaces obrigatórias                                               |
| Nomes         | Em inglês, no padrão `AccountService`, `AccountSelector`, `AccountTriggerHandler`, `AccountServiceTest` |
| CI/CD         | GitHub Actions, com deploy manual                                                                       |
| Documentação  | CLAUDE.md em português                                                                                  |

## O que foi criado

- **CLAUDE.md:** comandos, arquitetura, CI/CD e regras de desenvolvimento Salesforce.
- **Classes base:** `TriggerHandler`, `ISelector` e `TriggerHandlerTest`.
- **`scripts/check-apex-architecture.js`:** reprova classes e triggers fora do padrão. Roda no pre-commit e no CI, porque uma interface sozinha não obriga ninguém a usá-la.
- **`.github/workflows/ci.yml`:** formatação, arquitetura, ESLint, Jest e Code Analyzer. Em pull requests, também valida o deploy na org sem gravar.
- **`.github/workflows/deploy.yml`:** deploy manual a partir da `main`.
- **Secret `SFDX_AUTH_URL`:** criado no GitHub para o CI acessar a `devorg`. Testado no PR #1.

## Problemas resolvidos

| Problema                   | Causa                                                                                    | Solução                                       |
| -------------------------- | ---------------------------------------------------------------------------------------- | --------------------------------------------- |
| `npm ci` falhava no CI     | 7 pacotes sem versão no `package-lock.json`; o npm 11 local aceitava, o npm 10 do CI não | Entradas refeitas e testadas nas duas versões |
| Login na org falhava no CI | `--sfdx-url-stdin` não era a última opção do comando                                     | Ordem corrigida nos dois workflows            |

## Pendências

- [ ] Publicar as classes base na `devorg`: Actions > Deploy > Run workflow. Esse workflow nunca foi executado.
- [ ] Proteger a `main` em Settings > Rules > Rulesets, exigindo pull request e os três jobs do CI (não confirmado se já foi feito).
- [ ] Decidir se o repositório continua público. Ele foi aberto para acompanhar o CI.
- [ ] Definir a primeira funcionalidade (objeto ou processo).

## Pontos de atenção

- **Expiração do secret:** a Salesforce anunciou que esse tipo de login expiraria após 30 dias sem uso. Se "Autenticar na org" falhar, refaça o login com `sf org login web --alias devorg` e recrie o secret. Para produção, prefira JWT.
- **Code Analyzer local:** exige Python 3.10+, que não estava instalado na máquina. Sem ele, o comando termina com erro mesmo sem problema no código.
- **Salesforce CLI local:** estava na versão 2.102.6, com atualização disponível. As versões novas não mostram mais a URL de autenticação em `sf org display`; use `sf org auth show-sfdx-auth-url`.
- **Aura:** em um teste rápido, o ESLint reprovou a sintaxe padrão de um controller Aura. Ajuste a configuração antes de criar componentes Aura.
- **Fontes das regras:** o developer.salesforce.com bloqueou a leitura automática, então parte das regras do CLAUDE.md vem de resumos de busca. Em caso de dúvida, confira a documentação oficial.

## Como retomar

1. Atualize a cópia local: `git switch main`, `git pull` e `npm ci`.
2. Crie uma branch para a mudança e abra um pull request, para que a validação na org rode antes do merge.
3. Em uma nova sessão do Claude Code, peça para ler este arquivo e informe a funcionalidade desejada.
