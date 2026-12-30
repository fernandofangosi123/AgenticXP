/**
 * Único lugar com SOQL de LifecycleProcess__mdt.
 */
public with sharing class LifecycleProcessSelector implements ISelector, ILifecycleProcessSelector {
  /** Objeto consultado por este selector. */
  public Schema.SObjectType getSObjectType() {
    return LifecycleProcess__mdt.SObjectType;
  }

  /** Devolve as versões com os IDs informados. */
  public List<SObject> selectById(Set<Id> recordIds) {
    return [
      SELECT
        Id,
        DeveloperName,
        Process__c,
        Version__c,
        IsActive__c,
        Configuration__c
      FROM LifecycleProcess__mdt
      WHERE Id IN :recordIds
      WITH USER_MODE
    ];
  }

  /** Devolve todas as versões do processo, ativas ou não. */
  public List<LifecycleProcess__mdt> selectByProcess(String processName) {
    return selectByProcesses(new Set<String>{ processName });
  }

  /** Devolve todas as versões dos processos, ativas ou não. */
  public List<LifecycleProcess__mdt> selectByProcesses(
    Set<String> processNames
  ) {
    return [
      SELECT
        Id,
        DeveloperName,
        Process__c,
        Version__c,
        IsActive__c,
        Configuration__c
      FROM LifecycleProcess__mdt
      WHERE Process__c IN :processNames
      WITH USER_MODE
    ];
  }
}
