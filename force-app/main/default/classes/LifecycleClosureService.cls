/**
 * Barra o fechamento de registros com o Lifecycle em aberto ou, para quem tem a exceção, cancela-o.
 */
public with sharing class LifecycleClosureService implements ILifecycleClosureService {
  private static final String OVERRIDE_PERMISSION = 'CloseWithOpenLifecycle';
  private static final String STATUS_OPEN = 'Open';
  private static final String STATUS_CANCELLED = 'Cancelled';

  private final ILifecycleSelector selector = new LifecycleSelector();

  /** Devolve os registros que não podem fechar; com a exceção, cancela os Lifecycles em aberto. */
  public Set<Id> enforce(Set<Id> recordIds) {
    if (FeatureManagement.checkPermission(OVERRIDE_PERMISSION)) {
      cancelOpen(recordIds);
      return new Set<Id>();
    }
    Set<Id> blockedIds = new Set<Id>();
    for (
      Lifecycle__c lifecycle : onlyOpen(selector.selectByRecordIds(recordIds))
    ) {
      blockedIds.add(lifecycle.RecordId__c);
    }
    return blockedIds;
  }

  /** Cancela os Lifecycles em aberto dos registros e fecha o histórico. */
  public void cancelOpen(Set<Id> recordIds) {
    // Com trava, para não cancelar um Lifecycle que outra pessoa está concluindo.
    cancel(onlyOpen(selector.selectByRecordIdsForUpdate(recordIds)));
  }

  private List<Lifecycle__c> onlyOpen(List<Lifecycle__c> lifecycles) {
    List<Lifecycle__c> openLifecycles = new List<Lifecycle__c>();
    for (Lifecycle__c lifecycle : lifecycles) {
      if (lifecycle.Status__c == STATUS_OPEN) {
        openLifecycles.add(lifecycle);
      }
    }
    return openLifecycles;
  }

  // Não exige que o histórico corresponda ao stage: um fechamento permitido não pode ficar preso por isso.
  private void cancel(List<Lifecycle__c> lifecycles) {
    if (lifecycles.isEmpty()) {
      return;
    }
    List<Lifecycle__c> changes = new List<Lifecycle__c>();
    for (Lifecycle__c lifecycle : lifecycles) {
      changes.add(
        new Lifecycle__c(Id = lifecycle.Id, Status__c = STATUS_CANCELLED)
      );
    }
    new LifecycleWriter()
      .saveTransition(
        changes,
        new LifecycleStageHistorySelector()
          .selectOpenByLifecycleIds(new Map<Id, Lifecycle__c>(changes).keySet())
      );
  }
}
