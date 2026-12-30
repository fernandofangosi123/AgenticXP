# AGENTS.md

Este arquivo orienta agentes de código (Codex, Claude Code e outros) ao trabalhar neste repositório. O `CLAUDE.md` apenas importa este arquivo: edite as regras somente aqui.

## Estado do projeto

Projeto Salesforce DX (`AgenticXP`, API de origem versão 68.0, sem namespace). Ainda não há funcionalidades de negócio: `force-app/main/default` contém só as classes base da arquitetura Apex, e o `README.md` é o modelo padrão.

`force-app` é o único diretório de pacote. O scaffold inclui pastas `extlClntApp*` (metadados OAuth de External Client Apps), além das pastas habituais de Apex, LWC, Aura e objetos.

## Comandos

Execute `npm ci` primeiro. Versione o `package-lock.json`: o CI depende dele.

```bash
# Lint (somente JavaScript de Aura e LWC; Apex não passa por lint)
npm run lint

# Formatar / verificar formatação (inclui Apex e XML de metadados via plugins)
npm run prettier
npm run prettier:verify

# Verificar o padrão de camadas Apex
npm run check:apex

# Testes Jest de LWC
npm run test:unit
npm run test:unit:coverage
npm run test:unit -- -- caminho/do/componente.test.js   # um único arquivo
npm run test:unit -- -- -t "nome do teste"              # um único teste pelo nome

# Operações na org (use --target-org <alias> para substituir a org padrão)
sf config get target-org
sf org create scratch --definition-file config/project-scratch-def.json --alias <alias> --set-default
sf project deploy start --source-dir force-app
sf project deploy start --dry-run --source-dir force-app   # somente validação
sf project retrieve start --source-dir force-app

# Testes Apex (executados na org; faça o deploy antes)
sf apex run test --tests MinhaClasseTest --result-format human --code-coverage --wait 10
sf apex run test --tests MinhaClasseTest.meuMetodo --result-format human --wait 10

# Apex anônimo / SOQL
sf apex run --file scripts/apex/hello.apex
sf data query --file scripts/soql/account.soql
```

Os argumentos do Jest precisam do segundo `--`: o npm consome o primeiro, e o `sfdx-lwc-jest` repassa somente o que vem depois do seu próprio.

## Arquitetura Apex

Fluxo: trigger → `<Objeto>TriggerHandler` → `<Objeto>Service` → `<Objeto>Selector`. Nomes de classes, métodos e variáveis em inglês.

| Papel    | Nome                    | Contrato obrigatório                                          |
| -------- | ----------------------- | ------------------------------------------------------------- |
| Trigger  | `AccountTrigger`        | corpo só com `new AccountTriggerHandler().run();`             |
| Handler  | `AccountTriggerHandler` | `extends TriggerHandler`; sobrescreve só os eventos usados    |
| Service  | `AccountService`        | `implements IAccountService` (crie uma interface por service) |
| Selector | `AccountSelector`       | `implements ISelector`; único lugar com SOQL do objeto        |
| Teste    | `AccountServiceTest`    | `@IsTest`                                                     |

- Declare variáveis e parâmetros pelo tipo da interface (`IAccountService`), para permitir substituição nos testes.
- `scripts/check-apex-architecture.js` verifica esse padrão no pre-commit e no CI. Ele se baseia no sufixo do nome e só detecta SOQL inline (`[SELECT ...]`), não `Database.query`. Se o padrão mudar, atualize o script junto; não contorne a verificação.

## CI/CD (GitHub Actions)

- `ci.yml` (pull requests e push na `main`): formatação, `check:apex`, ESLint, Jest e Code Analyzer. Em pull requests, também valida o deploy na org com `--dry-run`.
- `deploy.yml`: deploy manual a partir da `main` (Actions > Deploy > Run workflow).
- A autenticação usa o secret `SFDX_AUTH_URL` do repositório. Sem ele, a validação na org é ignorada com um aviso e o deploy falha.

## Pontos de atenção

- **Hook de pre-commit** (Husky + lint-staged): reescreve os arquivos em stage com o Prettier, executa o ESLint no JavaScript de Aura/LWC em stage e roda os testes Jest relacionados aos arquivos LWC em stage. Em seguida, executa `npm run check:apex`.
- **ESLint**: usa flat config (`eslint.config.js`), com blocos separados para Aura, LWC, testes de LWC e `jest-mocks`. Não adicione arquivos `.eslintrc`.
- **`.forceignore`**: exclui `package.xml` e as pastas `__tests__` dos deploys e retrieves.

## Regras de desenvolvimento Salesforce

Valem para a API 68.0. Não use recursos beta ou de versões superiores sem antes consultar o usuário.

### Versão da API

- Declare sharing e modo de acesso sempre de forma explícita. Desde a 67.0, SOQL e DML rodam em user mode por padrão, e classes sem declaração aplicam sharing; exemplos escritos para versões anteriores supõem o contrário.
- Para GraphQL em LWC, importe de `lightning/graphql`, inclusive para mutations (`executeMutation`). Use `lightning/uiGraphQLApi` somente em componentes que precisem funcionar offline.
- Para percorrer resultados SOQL muito grandes em Queueables encadeados, considere Apex Cursors (`Database.getCursor`) como alternativa a Batch.
- Declare `protected`, `public` ou `global` em todo método `abstract` ou `override`; sem isso a classe não compila.
- Crie os `*-meta.xml` com `<apiVersion>68.0</apiVersion>`, igual ao `sfdx-project.json`.

### Segurança

- Declare `with sharing` em toda classe que seja ponto de entrada. Use `without sharing` somente em classe pequena e isolada, com um comentário que justifique.
- Use `WITH USER_MODE` em SOQL e `insert as user` / `update as user` (ou `AccessLevel.USER_MODE` nos métodos `Database.*`) nas operações feitas em nome do usuário. Justifique em comentário todo uso de system mode.
- Nunca use `WITH SECURITY_ENFORCED`: foi removido na 67.0 e não compila.
- Em SOQL dinâmico, passe valores com `Database.queryWithBinds` e valide nomes de objetos e campos contra uma lista permitida. Não concatene entrada do usuário.
- Faça callouts com `callout:Nome_Da_Named_Credential/caminho`, usando Named Credential com External Credential. Não crie Named Credentials legadas nem coloque segredos no código, em Custom Metadata ou na URL.
- Para integrações OAuth, crie External Client Apps. Não crie Connected Apps: a criação está bloqueada por padrão desde a Spring '26, inclusive via Metadata API.

### Apex

- Receba e processe coleções em services e handlers. Não coloque SOQL, DML, callout ou enfileiramento de job dentro de loops.
- Mantenha triggers, controllers `@AuraEnabled` e métodos `@InvocableMethod` finos: eles validam a entrada e delegam para uma classe de serviço.
- Escolha o processamento assíncrono assim:
  - Queueable: padrão para callouts e operações longas. Não crie novos métodos `@future`.
  - Batch: volumes muito grandes de registros.
  - Schedulable: somente para agendar; delegue o trabalho a um Queueable ou Batch.
  - Platform Events ou Change Data Capture: notificar sistemas externos ou desacoplar processos.
- Associe um `System.Finalizer` aos Queueables cuja falha precise de registro ou nova tentativa.
- Em controllers de LWC, lance `AuraHandledException` com mensagem segura para o usuário. Não engula exceções em `catch` vazio.
- Ao usar DML parcial (`allOrNone = false`), percorra os `SaveResult` e trate cada erro.

### Triggers e Flow

- Crie no máximo um trigger por objeto, sem lógica no corpo; a ordem de execução entre vários triggers não é garantida.
- Não misture Flow e trigger Apex como pontos de entrada no mesmo objeto. Verifique o que já existe antes de criar automação.
- Use Flow record-triggered para automações simples e de baixo volume; use trigger Apex quando houver muitas automações, grande volume ou vários DMLs encadeados.
- Para alterar campos do próprio registro, use before-save (Flow) ou before insert/update (Apex), sem DML adicional.
- Evite recursão comparando `Trigger.new` com `Trigger.oldMap` (ou `$Record` com `$Record__Prior` no Flow), e não com uma variável booleana estática.
- Não chame `Database.executeBatch` nem `System.schedule` a partir de triggers. Enfileire Queueable em trigger só quando necessário, no máximo um por transação.

### SOQL e dados

- Filtre por campos indexados e seletivos. Em objetos com mais de 200 mil registros, uma consulta não seletiva dentro de trigger lança exceção.
- Não dependa de `!=`, `NOT IN`, `LIKE '%termo'` ou comparação com `null` como único filtro: em geral, não usam índice.
- Busque dados relacionados com subqueries ou relacionamentos pai-filho, em vez de consultas separadas por registro.

### LWC

- Crie componentes novos em LWC. Use Aura somente quando o recurso não tiver suporte em LWC, e registre o motivo.
- Acesse dados nesta ordem de preferência: `lightning-record-form` e variantes; wire adapters do Lightning Data Service; GraphQL; Apex.
- Use uma única fonte de dados por registro: Apex e LDS têm caches separados.
- Após alterar dados via Apex, chame `refreshApex()` para dados obtidos por `@wire` de Apex e `notifyRecordUpdateAvailable()` para dados do LDS. Não use `getListUi`.
- Use `@AuraEnabled(cacheable=true)` somente em métodos de leitura; é obrigatório para `@wire` e não permite DML.
- Use `lwc:if`, `lwc:elseif` e `lwc:else`, nunca `if:true` / `if:false`. Coloque negações e comparações em getters.
- Importe objetos e campos de `@salesforce/schema` e textos de `@salesforce/label`, em vez de strings fixas.
- Dispare eventos com `bubbles: false, composed: false`. Em `detail`, envie primitivos ou uma cópia do objeto. Entre componentes sem ancestral comum, use Lightning Message Service, não `pubsub`.
- Trate `error` em todo `@wire` e em toda chamada imperativa, e mostre o estado de erro na interface.
- Prefira componentes base `lightning-*`; em marcação própria, garanta rótulos e navegação por teclado.
- Use o SLDS 2 sempre que possível: componentes base primeiro, depois blueprints e classes utilitárias `slds-*`, e CSS próprio só quando eles não bastarem. Se algo não puder seguir o SLDS 2, registre o motivo.
- Em CSS próprio, use os styling hooks globais `--slds-g-*` com valor de fallback (`var(--slds-g-color-surface-1, #ffffff)`), em vez de fixar cores, espaçamentos, fontes, bordas ou sombras. Não use design tokens do SLDS 1 (`--lwc-*`, `token()`) nem sobrescreva classes `.slds-*`; crie uma classe própria.
- Valide a marcação e o CSS dos componentes com `npx @salesforce-ux/slds-linter@latest lint force-app` e corrija também os avisos: eles não alteram o código de saída.

### Testes

- Use a classe `Assert` (`Assert.areEqual`, `Assert.isTrue`, `Assert.fail`), não `System.assert*`, e inclua mensagem.
- Não use `@IsTest(SeeAllData=true)`. Crie os dados em `@TestSetup` ou em uma classe factory de teste.
- Cubra, em cada trigger ou service, os casos positivo, negativo e em massa (200 registros). Use `System.runAs` para testar permissões.
- Simule callouts com `Test.setMock`. Faça o DML de preparação antes de `Test.startTest()` e execute o callout depois.
- Verifique resultados assíncronos somente após `Test.stopTest()`.
- Em Jest, limpe `document.body` no `afterEach` e emita dados diretamente pelo adapter simulado (`getRecord.emit(...)`). Não use `registerLdsTestWireAdapter` nem `registerApexTestWireAdapter`.

### Metadados

- Nomeie objetos, campos, Custom Metadata Types e permission sets em inglês e PascalCase, sem sublinhado: `LifecycleProcess__mdt`, `IsActive__c`, `LifecycleConfigReader`. O único sublinhado é o do sufixo (`__c`, `__mdt`). Rótulos (`label`, `pluralLabel`), textos de ajuda e mensagens de erro também ficam em inglês.
- Conceda acesso por permission sets e permission set groups, não por profiles. Todo objeto, campo ou classe Apex novo deve vir com o permission set correspondente.
- Não fixe IDs de registros, record types ou profiles, nem URLs de org. Resolva por DeveloperName e guarde configurações em Custom Metadata Types.
- Preencha `description` em todo objeto, campo, Flow e permission set novo, sempre em inglês. A regra vale para a descrição de qualquer metadado, inclusive ao alterar um existente.

### Deploy e qualidade

- Use somente comandos `sf`; não use `sfdx force:*` nem `sf scanner`, que foram descontinuados.
- Confirme a org de destino com `sf config get target-org` antes de qualquer deploy, e use `--target-org` explícito fora de scratch orgs.
- Antes de concluir uma alteração, execute `sf code-analyzer run --workspace force-app --severity-threshold 2` e corrija as violações. O comando exige Python 3.10+; sem ele, aparece uma única violação crítica `UninstantiableEngineError`, que é do ambiente e não do código.
- Para produção, execute `sf project deploy validate --source-dir force-app --test-level RunLocalTests` e depois `sf project deploy quick --job-id <id>` (o ID vale por 10 dias). Em sandbox, use `deploy start`.
- Não use `--test-level RunRelevantTests`: ainda é beta.

### Agentforce (se for adotado)

- Escreva `label` e `description` específicos em `@InvocableMethod` e em cada `@InvocableVariable`: o agente os usa para escolher e preencher a ação.
- Receba e devolva listas, com a saída no mesmo tamanho e ordem da entrada. Devolva erros em um campo estruturado do resultado, não como exceção.
- Execute ações `with sharing` e em user mode, devolva somente os campos necessários e, em ações privadas, verifique a identidade do usuário antes de agir.
- Execute os testes do agente com `sf agent test run --api-name <nome> --wait 10`.
