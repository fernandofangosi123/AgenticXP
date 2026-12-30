/**
 * Único lugar com SOQL de Lifecycle__c.
 *
 * Usa without sharing porque o Lifecycle é privado e pertence a quem abriu o registro primeiro:
 * os demais leitores do registro de origem também precisam encontrá-lo.
 */
public without sharing class LifecycleSelector implements ISelector, ILifecycleSelector {
  /** Objeto consultado por este selector. */
  public Schema.SObjectType getSObjectType() {
    return Lifecycle__c.SObjectType;
  }

  /** Devolve os Lifecycles com os IDs informados que o usuário pode ler. */
  public List<SObject> selectById(Set<Id> recordIds) {
    return [
      SELECT
        Id,
        RecordId__c,
        ObjectApiName__c,
        ProcessKey__c,
        ProcessVersion__c,
        TotalStages__c,
        CurrentStageKey__c,
        Status__c
      FROM Lifecycle__c
      WHERE Id IN :recordIds
      WITH USER_MODE
    ];
  }

  /** Devolve os Lifecycles dos registros de origem, em system mode. */
  public List<Lifecycle__c> selectByRecordIds(Set<Id> recordIds) {
    Set<String> textIds = toText(recordIds);
    // System mode: o acesso é definido pela leitura do registro de origem, já conferida.
    return [
      SELECT
        Id,
        RecordId__c,
        ObjectApiName__c,
        ProcessKey__c,
        ProcessVersion__c,
        TotalStages__c,
        CurrentStageKey__c,
        Status__c
      FROM Lifecycle__c
      WHERE RecordId__c IN :textIds
      WITH SYSTEM_MODE
    ];
  }

  /** Devolve os Lifecycles dos registros de origem, em system mode, e os trava. */
  public List<Lifecycle__c> selectByRecordIdsForUpdate(Set<Id> recordIds) {
    Set<String> textIds = toText(recordIds);
    // System mode: o acesso é definido pela edição do registro de origem, já conferida.
    return [
      SELECT
        Id,
        RecordId__c,
        ObjectApiName__c,
        ProcessKey__c,
        ProcessVersion__c,
        TotalStages__c,
        CurrentStageKey__c,
        Status__c
      FROM Lifecycle__c
      WHERE RecordId__c IN :textIds
      WITH SYSTEM_MODE
      FOR UPDATE
    ];
  }

  private Set<String> toText(Set<Id> recordIds) {
    Set<String> textIds = new Set<String>();
    for (Id recordId : recordIds) {
      textIds.add(recordId);
    }
    return textIds;
  }
}
