/**
 * Único lugar com SOQL de Lifecycle_Process__mdt.
 */
public with sharing class LifecycleProcessSelector implements ISelector, ILifecycleProcessSelector {
  /** Objeto consultado por este selector. */
  public Schema.SObjectType getSObjectType() {
    return Lifecycle_Process__mdt.SObjectType;
  }

  /** Devolve as versões com os IDs informados. */
  public List<SObject> selectById(Set<Id> recordIds) {
    return [
      SELECT
        Id,
        DeveloperName,
        Process__c,
        Version__c,
        Is_Active__c,
        Configuration__c
      FROM Lifecycle_Process__mdt
      WHERE Id IN :recordIds
      WITH USER_MODE
    ];
  }

  /** Devolve todas as versões do processo, ativas ou não. */
  public List<Lifecycle_Process__mdt> selectByProcess(String processName) {
    return [
      SELECT
        Id,
        DeveloperName,
        Process__c,
        Version__c,
        Is_Active__c,
        Configuration__c
      FROM Lifecycle_Process__mdt
      WHERE Process__c = :processName
      WITH USER_MODE
    ];
  }
}
