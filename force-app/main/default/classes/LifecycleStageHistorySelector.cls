/**
 * Único lugar com SOQL de LifecycleStageHistory__c.
 *
 * Usa without sharing porque o histórico herda o acesso do Lifecycle, que é privado e pertence a quem
 * abriu o registro primeiro: os demais editores do registro de origem também precisam avançá-lo.
 */
public without sharing class LifecycleStageHistorySelector implements ISelector {
  /** Objeto consultado por este selector. */
  public Schema.SObjectType getSObjectType() {
    return LifecycleStageHistory__c.SObjectType;
  }

  /** Devolve as passagens com os IDs informados que o usuário pode ler. */
  public List<SObject> selectById(Set<Id> recordIds) {
    return [
      SELECT Id, Lifecycle__c, StageKey__c, EnteredAt__c, ExitedAt__c
      FROM LifecycleStageHistory__c
      WHERE Id IN :recordIds
      WITH USER_MODE
    ];
  }

  /**
   * Devolve as passagens abertas dos Lifecycles, em system mode. Quem chama deve conferir antes o
   * acesso aos registros de origem.
   */
  public List<LifecycleStageHistory__c> selectOpenByLifecycleIds(
    Set<Id> lifecycleIds
  ) {
    // System mode: o acesso é definido pelo registro de origem, já conferido.
    return [
      SELECT Id, Lifecycle__c, StageKey__c
      FROM LifecycleStageHistory__c
      WHERE Lifecycle__c IN :lifecycleIds AND ExitedAt__c = NULL
      WITH SYSTEM_MODE
    ];
  }
}
