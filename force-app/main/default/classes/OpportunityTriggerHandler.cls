/**
 * Impede ganhar Opportunities com o Lifecycle em aberto e cancela o Lifecycle das perdidas.
 */
public with sharing class OpportunityTriggerHandler extends TriggerHandler {
  private static final String BLOCKED_MESSAGE = 'Complete the Lifecycle before winning this opportunity.';

  // After update: a Opportunity já passou pelas validações quando o Lifecycle é cancelado.
  protected override void afterUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    Map<Id, Opportunity> winningById = new Map<Id, Opportunity>();
    Set<Id> losingIds = new Set<Id>();
    for (Opportunity record : (List<Opportunity>) newRecords) {
      Opportunity previous = (Opportunity) oldMap.get(record.Id);
      // Compara ganho e perda, e não só IsClosed: passar de perdida para ganha também é ganhar.
      if (record.IsWon && !previous.IsWon) {
        winningById.put(record.Id, record);
      } else if (isLost(record) && !isLost(previous)) {
        losingIds.add(record.Id);
      }
    }
    ILifecycleClosureService service = new LifecycleClosureService();
    if (!winningById.isEmpty()) {
      for (Id blockedId : service.enforce(winningById.keySet())) {
        winningById.get(blockedId).addError(BLOCKED_MESSAGE);
      }
    }
    if (!losingIds.isEmpty()) {
      service.cancelOpen(losingIds);
    }
  }

  private Boolean isLost(Opportunity record) {
    return record.IsClosed && !record.IsWon;
  }
}
