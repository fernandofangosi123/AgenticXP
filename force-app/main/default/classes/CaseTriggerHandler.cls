/**
 * Impede o fechamento de Cases com o Lifecycle em aberto.
 */
public with sharing class CaseTriggerHandler extends TriggerHandler {
  private static final String BLOCKED_MESSAGE = 'Complete the Lifecycle before closing this case.';

  // After update: o Case já passou pelas validações quando o Lifecycle é cancelado.
  protected override void afterUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    Map<Id, Case> closingById = new Map<Id, Case>();
    for (Case record : (List<Case>) newRecords) {
      Case previous = (Case) oldMap.get(record.Id);
      if (record.IsClosed && !previous.IsClosed) {
        closingById.put(record.Id, record);
      }
    }
    if (closingById.isEmpty()) {
      return;
    }
    ILifecycleClosureService service = new LifecycleClosureService();
    for (Id blockedId : service.enforce(closingById.keySet())) {
      closingById.get(blockedId).addError(BLOCKED_MESSAGE);
    }
  }
}
