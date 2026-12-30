# Arquitetura: Lifecycle

Modelo de dados para acompanhar o ciclo de vida de registros de processos na API 68.0.

## Diagrama ER

```mermaid
erDiagram
    Lifecycle__c ||--o{ LifecycleStageHistory__c : "possui (master-detail, cascata)"

    Lifecycle__c {
        id Id PK
        autonumber Name "LC-9 dígitos, imutável"
        text RecordId__c UK "18 alfanuméricos, único case insensitive, sem lookup, imutável"
        text ObjectApiName__c "obrigatório, imutável"
        text ProcessKey__c "obrigatório, imutável"
        number ProcessVersion__c "positivo, imutável"
        number TotalStages__c "obrigatório, positivo, imutável"
        text CurrentStageKey__c "obrigatório, preservado após encerrar"
        number OpenStagesCount__c "calculado"
        text Status__c "Open | Completed | Cancelled, obrigatório"
    }

    LifecycleStageHistory__c {
        id Id PK
        autonumber Name "LSH-9 dígitos"
        lookup Lifecycle__c FK "master-detail, cascata, obrigatório, imutável"
        text StageKey__c "obrigatório, imutável"
        datetime EnteredAt__c "obrigatório, imutável"
        lookup EnteredBy__c FK "User, obrigatório, imutável"
        datetime ExitedAt__c "opcional, >= EnteredAt__c, preenchível uma vez"
    }
```

`OpenStagesCount__c` é um rollup em `Lifecycle__c` (visitas sem `ExitedAt__c`), limitado a no máximo 1. `EnteredBy__c` referencia `User`, fora do diagrama.

## Decisões aprovadas

### Lifecycle__c

- `Name` no formato `LC-` + 9 dígitos. `RecordId__c` em texto com 18 caracteres alfanuméricos, único sem diferenciar maiúsculas/minúsculas, sem lookup para o registro de origem.
- `ObjectApiName__c`, `ProcessKey__c`, `ProcessVersion__c` e `TotalStages__c` obrigatórios. `TotalStages__c` e `ProcessVersion__c` são inteiros positivos.
- `Name`, `RecordId__c`, `ObjectApiName__c`, `ProcessKey__c`, `ProcessVersion__c` e `TotalStages__c` imutáveis, inclusive o ID.
- `Status__c` obrigatório: inicia em `Open` (Em aberto) e transiciona para `Completed` (Concluído) ou `Cancelled` (Cancelado), ambos terminais.
- `CurrentStageKey__c` é preservado após o encerramento.

### LifecycleStageHistory__c

- `Name` no formato `LSH-` + 9 dígitos.
- `Lifecycle__c` é master-detail com cascata de exclusão.
- `StageKey__c`, `EnteredAt__c` e `EnteredBy__c` (lookup para `User`) obrigatórios e imutáveis.
- `ExitedAt__c` opcional, maior ou igual a `EnteredAt__c` e preenchível apenas uma vez.
- Uma linha por visita ao estágio, inclusive em retorno. rollup `OpenStagesCount__c` em `Lifecycle__c` deve ser sempre menor ou igual a 1.

### Segurança e relatórios

- `Lifecycle__c`: compartilhamento interno e externo `Private`.
- `LifecycleStageHistory__c`: `ControlledByParent`.
- Permission set `LifecycleRead` com leitura em ambos os objetos, exceto o contador `OpenStagesCount__c`.
- Ambos os objetos admitem relatórios. Não há abas, atividades, feeds ou pesquisa global.

### Avanço de stage

- `LifecycleService.advance` é o único caminho de avanço. Ele exige acesso de edição ao registro de origem e recebe o stage que o usuário via; o destino é sempre o próximo da versão gravada.
- O Lifecycle é travado com `FOR UPDATE` antes das checagens. Em avanços simultâneos, só o primeiro vale.
- A passagem atual é fechada, a próxima é aberta e o Lifecycle é atualizado na mesma transação. No último stage, a passagem é fechada e a situação muda para `Completed`.
- Em lote, um registro que não possa avançar impede todos os outros.
- O banco admite zero passagens abertas. Se a passagem aberta faltar ou for de outro stage, por ajuste manual, o avanço é recusado: o administrador deve alinhar o histórico a `CurrentStageKey__c`.

### Fechamento do Case

- `CaseTrigger` barra, por qualquer canal, a mudança de aberto para fechado enquanto o Lifecycle estiver em aberto. A regra vale também para administradores e integrações.
- Com a Custom Permission `CloseWithOpenLifecycle` (permission set `LifecycleClosureOverride`), o Case fecha, o Lifecycle passa a `Cancelled` e a passagem aberta é fechada, na mesma transação. Um histórico inconsistente não impede o cancelamento.
- O fechamento é identificado por `Case.IsClosed`, sem nomes de status no código. Reabrir o Case não altera o Lifecycle.

### Fechamento da Opportunity

- `OpportunityTrigger` barra, por qualquer canal, a mudança para um stage ganho enquanto o Lifecycle estiver em aberto, inclusive a partir de um stage perdido. A regra vale também para administradores e integrações.
- Mudar para um stage perdido é sempre permitido: o Lifecycle em aberto passa a `Cancelled` e a passagem aberta é fechada, na mesma transação e sem exigir permissão especial.
- A Custom Permission `CloseWithOpenLifecycle` é a mesma do Case: com ela, a Opportunity é ganha e o Lifecycle em aberto passa a `Cancelled`.
- Ganho e perda são identificados por `IsWon` e `IsClosed`, sem nomes de stage no código. Reabrir a Opportunity não altera o Lifecycle.

### Componente na Record Page

- `lifecycleTracker` é o componente exposto, e sua única propriedade é o nome do processo. `lifecycleStagePanel` mostra os campos de um stage. Por enquanto, o componente só é oferecido para desktop.
- `LifecycleController.openRecord` devolve os stages da versão gravada, também em Lifecycles concluídos e cancelados. Os campos que o usuário não pode ler não são enviados; só entram no total de pendências.
- Um erro de configuração volta em `configurationError`, e não como exceção, para a página distingui-lo de uma falha inesperada. O que tiver sido gravado na chamada é desfeito.
- Clicar em um stage muda só o que é exibido. A trilha segue o padrão de abas: setas, Home e End percorrem os stages.
- Só os campos do stage atual são editáveis, com o Lifecycle em aberto e acesso de edição ao registro (`canEdit`). A gravação é do Lightning Data Service.
- Os campos exigidos pelo stage não são marcados como `required` no formulário: isso impediria salvar com pendências. As pendências são sempre recalculadas no servidor, depois de salvar ou quando o registro muda em outra parte da página.
- O formulário do stage atual fica oculto, e não é removido, durante a consulta a outro stage, para não perder o texto digitado.
- O botão de avanço só aparece no stage atual, para quem pode editar o registro. Alterações não salvas e pendências que bloqueiam o desabilitam, com o motivo ao lado; o servidor repete a checagem.
- Se o avanço for recusado, o componente mostra a mensagem e recarrega a situação atual, porque outra pessoa pode ter mudado o stage.
- O blueprint de Path do SLDS não comporta ícone, situação e pendências em cada stage; por isso a trilha tem CSS próprio, com styling hooks.
- Os textos ficam em Custom Labels em inglês, com tradução `pt_BR`. A org de destino precisa ter o Translation Workbench ativo.

### Configuração após o deploy

Em **Setup → Sharing Settings → Edit**, desmarque **Grant Access Using Hierarchies** em Lifecycle e salve antes de liberar o acesso. Essa opção não está definida nos XML do pacote. Verifique com um superior sem compartilhamento explícito se o Lifecycle do subordinado e suas passagens permanecem privados.

Os campos universalmente obrigatórios herdam o acesso de leitura do objeto. O permission set declara a leitura dos campos opcionais de saída e de usuário de entrada. A regra `RequiredUser` torna o usuário obrigatório na gravação.

### Fora do escopo

- Migração de versões e reinicialização. A unicidade continua valendo após conclusão ou cancelamento.
- Sincronizar compartilhamento com o registro de origem. O ID textual não transmite acesso.
- Órfãos são aceitos (exclusão ou merge do registro de origem).
