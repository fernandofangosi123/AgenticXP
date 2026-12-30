/**
 * Devolve o Lifecycle dos registros e o cria na primeira abertura.
 */
public with sharing class LifecycleService implements ILifecycleService {
  private static final String STATUS_OPEN = 'Open';

  private final ILifecycleSelector selector;
  private final ILifecycleProcessService processService;
  private final ILifecyclePendingService pendingService;

  /** Usa as dependências padrão. */
  public LifecycleService() {
    this(
      new LifecycleSelector(),
      new LifecycleProcessService(),
      new LifecyclePendingService()
    );
  }

  @TestVisible
  private LifecycleService(
    ILifecycleSelector selector,
    ILifecycleProcessService processService,
    ILifecyclePendingService pendingService
  ) {
    this.selector = selector;
    this.processService = processService;
    this.pendingService = pendingService;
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
    addMissing(states, recordIds, processName, sourceSelector);
    addPending(states.values(), objectType);
    return states;
  }

  private void addMissing(
    Map<Id, LifecycleState> states,
    Set<Id> recordIds,
    String processName,
    SourceRecordSelector sourceSelector
  ) {
    Set<Id> missingIds = missingFrom(states, recordIds);
    if (missingIds.isEmpty()) {
      return;
    }
    for (Id closedId : sourceSelector.selectClosedIds(missingIds)) {
      LifecycleState state = new LifecycleState();
      state.recordId = closedId;
      state.isClosedWithoutLifecycle = true;
      states.put(closedId, state);
    }
    missingIds = missingFrom(states, recordIds);
    if (!missingIds.isEmpty()) {
      create(missingIds, processName, sourceSelector.getSObjectType());
      // Relê do banco: outro usuário pode ter criado o Lifecycle ao mesmo tempo.
      addExisting(states, missingIds, processName);
      if (!missingFrom(states, recordIds).isEmpty()) {
        throw new LifecycleException('The Lifecycle could not be created.');
      }
    }
  }

  // Só um Lifecycle em aberto tem pendências: os demais não mudam mais.
  private void addPending(
    List<LifecycleState> states,
    Schema.SObjectType objectType
  ) {
    List<LifecycleState> openStates = new List<LifecycleState>();
    Map<String, Set<Integer>> versionsByProcess = new Map<String, Set<Integer>>();
    for (LifecycleState state : states) {
      if (state.status != STATUS_OPEN) {
        continue;
      }
      openStates.add(state);
      if (!versionsByProcess.containsKey(state.processName)) {
        versionsByProcess.put(state.processName, new Set<Integer>());
      }
      versionsByProcess.get(state.processName).add(state.version);
    }
    if (openStates.isEmpty()) {
      return;
    }

    Map<String, LifecycleProcessConfig> configs = processService.getVersions(
      versionsByProcess,
      objectType
    );
    Map<Id, LifecycleProcessConfig.Stage> stageByRecordId = new Map<Id, LifecycleProcessConfig.Stage>();
    for (LifecycleState state : openStates) {
      stageByRecordId.put(state.recordId, requireCurrentStage(state, configs));
    }
    Map<Id, LifecyclePending> pendingByRecordId = pendingService.evaluate(
      stageByRecordId,
      objectType
    );
    for (LifecycleState state : openStates) {
      state.pending = pendingByRecordId.get(state.recordId);
    }
  }

  private LifecycleProcessConfig.Stage requireCurrentStage(
    LifecycleState state,
    Map<String, LifecycleProcessConfig> configs
  ) {
    LifecycleProcessConfig.Stage stage = configs.get(
        LifecycleProcessConfig.keyOf(state.processName, state.version)
      )
      .getStage(state.currentStageKey);
    if (stage == null) {
      throw new LifecycleConfigException(
        'Process "' +
          state.processName +
          '", version ' +
          state.version +
          ': the current stage "' +
          state.currentStageKey +
          '" does not exist. Restore it in that version.'
      );
    }
    return stage;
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
