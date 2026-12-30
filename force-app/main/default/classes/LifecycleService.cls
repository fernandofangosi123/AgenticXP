/**
 * Devolve o Lifecycle dos registros e o cria na primeira abertura.
 */
public with sharing class LifecycleService implements ILifecycleService {
  private static final String STATUS_OPEN = 'Open';

  private final ILifecycleSelector selector;
  private final ILifecycleProcessService processService;

  /** Usa as dependências padrão. */
  public LifecycleService() {
    this(new LifecycleSelector(), new LifecycleProcessService());
  }

  @TestVisible
  private LifecycleService(
    ILifecycleSelector selector,
    ILifecycleProcessService processService
  ) {
    this.selector = selector;
    this.processService = processService;
  }

  /** Devolve o Lifecycle de cada registro e cria os que faltam. */
  public Map<Id, LifecycleState> getOrCreate(
    Set<Id> recordIds,
    String processName
  ) {
    Map<Id, LifecycleState> states = new Map<Id, LifecycleState>();
    if (recordIds.isEmpty()) {
      return states;
    }
    Schema.SObjectType objectType = requireSingleType(recordIds);
    SourceRecordSelector sourceSelector = new SourceRecordSelector(objectType);
    requireReadAccess(recordIds, sourceSelector);

    addExisting(states, recordIds, processName);
    Set<Id> missingIds = missingFrom(states, recordIds);
    if (missingIds.isEmpty()) {
      return states;
    }
    for (Id closedId : sourceSelector.selectClosedIds(missingIds)) {
      LifecycleState state = new LifecycleState();
      state.recordId = closedId;
      state.isClosedWithoutLifecycle = true;
      states.put(closedId, state);
    }
    missingIds = missingFrom(states, recordIds);
    if (!missingIds.isEmpty()) {
      create(missingIds, processName, objectType);
      // Relê do banco: outro usuário pode ter criado o Lifecycle ao mesmo tempo.
      addExisting(states, missingIds, processName);
      if (!missingFrom(states, recordIds).isEmpty()) {
        throw new LifecycleException('The Lifecycle could not be created.');
      }
    }
    return states;
  }

  private Schema.SObjectType requireSingleType(Set<Id> recordIds) {
    Set<Schema.SObjectType> types = new Set<Schema.SObjectType>();
    for (Id recordId : recordIds) {
      types.add(recordId?.getSObjectType());
    }
    if (types.size() > 1 || types.contains(null)) {
      throw new LifecycleException(
        'All records must have a valid ID and belong to the same object.'
      );
    }
    return types.iterator().next();
  }

  private void requireReadAccess(
    Set<Id> recordIds,
    SourceRecordSelector sourceSelector
  ) {
    Map<Id, SObject> readable = new Map<Id, SObject>(
      sourceSelector.selectById(recordIds)
    );
    if (!readable.keySet().containsAll(recordIds)) {
      throw new LifecycleAccessException(
        'The record does not exist or you do not have access to it.'
      );
    }
  }

  private void create(
    Set<Id> recordIds,
    String processName,
    Schema.SObjectType objectType
  ) {
    LifecycleProcessConfig config = processService.getActiveVersion(
      processName,
      objectType
    );
    String objectName = objectType.getDescribe().getName();
    List<Lifecycle__c> lifecycles = new List<Lifecycle__c>();
    for (Id recordId : recordIds) {
      lifecycles.add(
        new Lifecycle__c(
          RecordId__c = recordId,
          ObjectApiName__c = objectName,
          ProcessKey__c = config.processName,
          ProcessVersion__c = config.version,
          TotalStages__c = config.stages.size(),
          CurrentStageKey__c = config.stages[0].key,
          Status__c = STATUS_OPEN
        )
      );
    }
    new LifecycleWriter().insertWithFirstEntry(lifecycles);
  }

  private void addExisting(
    Map<Id, LifecycleState> states,
    Set<Id> recordIds,
    String processName
  ) {
    for (Lifecycle__c lifecycle : selector.selectByRecordIds(recordIds)) {
      LifecycleState state = toState(lifecycle, processName);
      states.put(state.recordId, state);
    }
  }

  private Set<Id> missingFrom(
    Map<Id, LifecycleState> states,
    Set<Id> recordIds
  ) {
    Set<Id> missingIds = new Set<Id>(recordIds);
    missingIds.removeAll(states.keySet());
    return missingIds;
  }

  private LifecycleState toState(Lifecycle__c lifecycle, String processName) {
    LifecycleState state = new LifecycleState();
    state.recordId = lifecycle.RecordId__c;
    state.lifecycleId = lifecycle.Id;
    state.processName = lifecycle.ProcessKey__c;
    state.version = lifecycle.ProcessVersion__c.intValue();
    state.totalStages = lifecycle.TotalStages__c.intValue();
    state.currentStageKey = lifecycle.CurrentStageKey__c;
    state.status = lifecycle.Status__c;
    if (!lifecycle.ProcessKey__c.equalsIgnoreCase(processName)) {
      state.warning =
        'This page uses the process "' +
        processName +
        '", but this record follows the process "' +
        lifecycle.ProcessKey__c +
        '".';
    }
    return state;
  }
}
