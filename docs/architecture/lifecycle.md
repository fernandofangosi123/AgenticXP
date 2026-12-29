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

### Configuração após o deploy

Em **Setup → Sharing Settings → Edit**, desmarque **Grant Access Using Hierarchies** em Lifecycle e salve antes de liberar o acesso. Essa opção não está definida nos XML do pacote. Verifique com um superior sem compartilhamento explícito se o Lifecycle do subordinado e suas passagens permanecem privados.

Os campos universalmente obrigatórios herdam o acesso de leitura do objeto. O permission set declara a leitura dos campos opcionais de saída e de usuário de entrada. A regra `RequiredUser` torna o usuário obrigatório na gravação.

### Fora do escopo

- Motor de execução: validar origem e objeto e manter a chave atual alinhada à passagem aberta e fechar a passagem ao encerrar, na mesma transação. O banco admite zero passagens abertas.
- Migração de versões e reinicialização. A unicidade continua valendo após conclusão ou cancelamento.
- Sincronizar compartilhamento com o registro de origem. O ID textual não transmite acesso.
- Órfãos são aceitos (exclusão ou merge do registro de origem).
