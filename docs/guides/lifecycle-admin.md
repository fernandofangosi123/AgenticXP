# Guia do administrador: Lifecycle

## Processos disponíveis

| Objeto | Processo (`Process Name`) | Versão ativa | Record Page        |
| ------ | ------------------------- | ------------ | ------------------ |
| Case   | `CaseSupport`             | 1            | `Case_Record_Page` |

O processo vale para todos os Record Types que usam a página. Em Case, os stages são Triage, Investigation e Resolution, e todos impedem o avanço enquanto houver campo obrigatório vazio.

## Permissões

| Permission set             | Para quem                                                                            |
| -------------------------- | ------------------------------------------------------------------------------------ |
| `LifecycleUser`            | Quem usa o componente na página do registro                                          |
| `LifecycleClosureOverride` | Só quem pode fechar o registro com o Lifecycle em aberto; o Lifecycle fica cancelado |

## Criar uma nova versão

Não edite nem apague uma versão em uso: os registros em andamento continuam na versão em que nasceram.

1. Em **Setup → Custom Metadata Types → Lifecycle Process → Manage Records**, crie um registro com o mesmo `Process` e o próximo número em `Version`, ainda inativo.
2. Copie o JSON da versão atual e altere-o. A ordem da lista define a sequência. Cada `key` deve ser única, e os campos devem ser do próprio objeto (`Account.Name`, por exemplo, não é aceito).
3. Desmarque `Is Active` na versão anterior e marque na nova. Entre os dois passos, novos registros mostram erro de configuração; faça a troca fora do horário de uso ou em um único deploy.
4. Abra um registro sem Lifecycle e confira os stages. Um JSON inválido aparece no componente como erro de configuração, com a causa.

Leve a mudança também para o repositório, em `force-app/main/default/customMetadata`.

## Incluir outro objeto

1. Crie o registro de Custom Metadata com um novo nome em `Process`, versão 1, ativo.
2. No Lightning App Builder, inclua o componente **Lifecycle** na Record Page do objeto e informe esse nome em **Process Name**.
3. Ative a página para o formato desktop. O componente ainda não é oferecido para celular.
4. Atribua `LifecycleUser` aos usuários.

O bloqueio de fechamento existe apenas para Case e Opportunity. Nos demais objetos, o componente só acompanha o processo.

## Corrigir um avanço feito por engano

O componente não volta stages. Para corrigir um Lifecycle **em aberto**, execute o script abaixo como administrador (Developer Console ou `sf apex run`), com o ID do registro e a `key` do stage correto. Ele fecha a passagem errada e abre outra no stage correto; o histórico do engano é preservado.

```apex
String recordId = 'ID_DE_18_CARACTERES';
String correctStage = 'triage';

Lifecycle__c lifecycle = [
  SELECT Id
  FROM Lifecycle__c
  WHERE RecordId__c = :recordId AND Status__c = 'Open'
  WITH SYSTEM_MODE
];
List<LifecycleStageHistory__c> openEntries = [
  SELECT Id
  FROM LifecycleStageHistory__c
  WHERE Lifecycle__c = :lifecycle.Id AND ExitedAt__c = NULL
  WITH SYSTEM_MODE
];
new LifecycleWriter()
  .saveTransition(
    new List<Lifecycle__c>{
      new Lifecycle__c(
        Id = lifecycle.Id,
        CurrentStageKey__c = correctStage,
        Status__c = 'Open'
      )
    },
    openEntries
  );
```

Um Lifecycle concluído ou cancelado é definitivo. A única saída é excluí-lo: na próxima abertura do registro, se ele não estiver fechado, um novo começa no primeiro stage da versão ativa. O histórico anterior é perdido.

## Antes de cada novo ambiente

1. Verifique se já há triggers ou Flows em Case e Opportunity:

   ```bash
   sf data query --use-tooling-api --target-org <alias> --query "SELECT Name, TableEnumOrId, Status FROM ApexTrigger WHERE TableEnumOrId IN ('Case', 'Opportunity')"
   sf data query --target-org <alias> --query "SELECT ApiName, TriggerType, TriggerObjectOrEventId FROM FlowDefinitionView WHERE IsActive = true AND TriggerType IN ('RecordBeforeSave', 'RecordAfterSave', 'RecordBeforeDelete')"
   ```

   Se houver algum além de `CaseTrigger` e `OpportunityTrigger`, avalie o conflito antes do deploy.

2. Se a org já tiver uma `Case_Record_Page`, compare-a com a do repositório: o deploy a substitui.
3. Ative o Translation Workbench, exigido pelas traduções.
4. Depois do deploy, ative a página como **Org Default** no Lightning App Builder: a ativação não faz parte do pacote.
5. Desmarque **Grant Access Using Hierarchies** em Lifecycle, em **Setup → Sharing Settings**.
