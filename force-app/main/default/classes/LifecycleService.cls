/**
 * Devolve o Lifecycle dos registros, cria-o na primeira abertura e o avança entre os stages.
 */
public with sharing class LifecycleService implements ILifecycleService {
  private static final String STATUS_OPEN = 'Open';
  private static final String STATUS_COMPLETED = 'Completed';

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
    List<LifecycleState> tracked = onlyWithLifecycle(states.values());
    Map<String, LifecycleProcessConfig> configs = loadConfigs(
      tracked,
      objectType
    );
    addStages(tracked, configs, objectType);
    addPending(onlyOpen(tracked), configs, objectType);
    Set<Id> editableIds = sourceSelector.selectEditableIds(recordIds);
    for (LifecycleState state : tracked) {
      state.canEdit = editableIds.contains(state.recordId);
    }
    return states;
  }

  /** Avança cada Lifecycle para o próximo stage, ou o conclui se estiver no último. */
  public Map<Id, LifecycleState> advance(
    Map<Id, String> expectedStageByRecordId,
    String processName
  ) {
    Map<Id, LifecycleState> states = new Map<Id, LifecycleState>();
    if (expectedStageByRecordId.isEmpty()) {
      return states;
    }
    Set<Id> recordIds = expectedStageByRecordId.keySet();
    Schema.SObjectType objectType = requireSingleType(recordIds);
    requireEditAccess(recordIds, objectType);

    // A trava vem antes das checagens: quem espera por ela já encontra o stage novo.
    for (Lifecycle__c lifecycle : lockLifecycles(recordIds)) {
      LifecycleState state = toState(lifecycle, processName);
      state.canEdit = true;
      states.put(state.recordId, state);
    }
    requireExpectedStage(states, expectedStageByRecordId);
    Map<String, LifecycleProcessConfig> configs = loadConfigs(
      states.values(),
      objectType
    );
    addPending(states.values(), configs, objectType);
    requireNoBlockingPending(states.values(), configs);

    moveToNextStage(states.values(), configs);
    addStages(states.values(), configs, objectType);
    addPending(onlyOpen(states.values()), configs, objectType);
    return states;
  }

  private void requireEditAccess(
    Set<Id> recordIds,
    Schema.SObjectType objectType
  ) {
    Set<Id> editableIds = new SourceRecordSelector(objectType)
      .selectEditableIds(recordIds);
    if (!editableIds.containsAll(recordIds)) {
      throw new LifecycleAccessException(
        'The record does not exist or you do not have access to edit it.'
      );
    }
  }

  private List<Lifecycle__c> lockLifecycles(Set<Id> recordIds) {
    try {
      return selector.selectByRecordIdsForUpdate(recordIds);
    } catch (QueryException e) {
      throw new LifecycleAdvanceException(
        'Someone else is updating this Lifecycle. Try again.',
        e
      );
    }
  }

  private void requireExpectedStage(
    Map<Id, LifecycleState> states,
    Map<Id, String> expectedStageByRecordId
  ) {
    for (Id recordId : expectedStageByRecordId.keySet()) {
      LifecycleState state = states.get(recordId);
      if (state == null) {
        throw new LifecycleAdvanceException('This record has no Lifecycle.');
      }
      if (state.status != STATUS_OPEN) {
        throw new LifecycleAdvanceException(
          'This Lifecycle is already closed and cannot be changed.'
        );
      }
      if (
        !state.currentStageKey.equals(expectedStageByRecordId.get(recordId))
      ) {
        throw new LifecycleAdvanceException(
          'Someone else has already changed the stage. Check the current stage before moving forward.'
        );
      }
    }
  }

  private void requireNoBlockingPending(
    List<LifecycleState> states,
    Map<String, LifecycleProcessConfig> configs
  ) {
    for (LifecycleState state : states) {
      if (
        state.pending.hasAny() &&
        requireCurrentStage(state, configs).blockOnPending
      ) {
        throw new LifecycleAdvanceException(
          'Complete the pending required fields before moving forward.'
        );
      }
    }
  }

  // Grava o avanço e atualiza os estados recebidos.
  private void moveToNextStage(
    List<LifecycleState> states,
    Map<String, LifecycleProcessConfig> configs
  ) {
    List<LifecycleStageHistory__c> openEntries = requireOpenEntries(states);
    List<Lifecycle__c> lifecycles = new List<Lifecycle__c>();
    for (LifecycleState state : states) {
      LifecycleProcessConfig.Stage next = configOf(state, configs)
        .getNextStage(requireCurrentStage(state, configs));
      if (next == null) {
        state.status = STATUS_COMPLETED;
        state.pending = null;
      } else {
        state.currentStageKey = next.key;
      }
      lifecycles.add(
        new Lifecycle__c(
          Id = state.lifecycleId,
          CurrentStageKey__c = state.currentStageKey,
          Status__c = state.status
        )
      );
    }
    new LifecycleWriter().saveTransition(lifecycles, openEntries);
  }

  // Um histórico que não corresponde ao stage atual foi alterado fora do processo.
  private List<LifecycleStageHistory__c> requireOpenEntries(
    List<LifecycleState> states
  ) {
    Set<Id> lifecycleIds = new Set<Id>();
    for (LifecycleState state : states) {
      lifecycleIds.add(state.lifecycleId);
    }
    List<LifecycleStageHistory__c> entries = new LifecycleStageHistorySelector()
      .selectOpenByLifecycleIds(lifecycleIds);
    Map<Id, String> openStageByLifecycleId = new Map<Id, String>();
    for (LifecycleStageHistory__c entry : entries) {
      openStageByLifecycleId.put(entry.Lifecycle__c, entry.StageKey__c);
    }
    for (LifecycleState state : states) {
      if (
        !state.currentStageKey.equals(
          openStageByLifecycleId.get(state.lifecycleId)
        )
      ) {
        throw new LifecycleAdvanceException(
          'The stage history does not match the current stage. Contact your administrator.'
        );
      }
    }
    return entries;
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
  private List<LifecycleState> onlyOpen(List<LifecycleState> states) {
    List<LifecycleState> openStates = new List<LifecycleState>();
    for (LifecycleState state : states) {
      if (state.status == STATUS_OPEN) {
        openStates.add(state);
      }
    }
    return openStates;
  }

  private List<LifecycleState> onlyWithLifecycle(List<LifecycleState> states) {
    List<LifecycleState> tracked = new List<LifecycleState>();
    for (LifecycleState state : states) {
      if (!state.isClosedWithoutLifecycle) {
        tracked.add(state);
      }
    }
    return tracked;
  }

  private Map<String, LifecycleProcessConfig> loadConfigs(
    List<LifecycleState> states,
    Schema.SObjectType objectType
  ) {
    if (states.isEmpty()) {
      return new Map<String, LifecycleProcessConfig>();
    }
    Map<String, Set<Integer>> versionsByProcess = new Map<String, Set<Integer>>();
    for (LifecycleState state : states) {
      if (!versionsByProcess.containsKey(state.processName)) {
        versionsByProcess.put(state.processName, new Set<Integer>());
      }
      versionsByProcess.get(state.processName).add(state.version);
    }
    return processService.getVersions(versionsByProcess, objectType);
  }

  // Registros na mesma versão compartilham a mesma lista de stages.
  private void addStages(
    List<LifecycleState> states,
    Map<String, LifecycleProcessConfig> configs,
    Schema.SObjectType objectType
  ) {
    Map<String, List<LifecycleState.StageView>> stagesByConfig = new Map<String, List<LifecycleState.StageView>>();
    for (LifecycleState state : states) {
      requireCurrentStage(state, configs);
      String key = LifecycleProcessConfig.keyOf(
        state.processName,
        state.version
      );
      if (!stagesByConfig.containsKey(key)) {
        stagesByConfig.put(key, toStageViews(configs.get(key), objectType));
      }
      state.stages = stagesByConfig.get(key);
    }
  }

  // O nome de um campo sem acesso de leitura nunca sai do servidor.
  private List<LifecycleState.StageView> toStageViews(
    LifecycleProcessConfig config,
    Schema.SObjectType objectType
  ) {
    Map<String, Schema.SObjectField> objectFields = objectType.getDescribe()
      .fields.getMap();
    List<LifecycleState.StageView> views = new List<LifecycleState.StageView>();
    for (LifecycleProcessConfig.Stage stage : config.stages) {
      LifecycleState.StageView view = new LifecycleState.StageView();
      view.key = stage.key;
      view.label = stage.label;
      view.icon = stage.icon;
      view.blockOnPending = stage.blockOnPending;
      for (LifecycleProcessConfig.StageField field : stage.fields) {
        Schema.DescribeFieldResult fieldDescribe = objectFields.get(
            field.apiName.toLowerCase()
          )
          .getDescribe();
        if (fieldDescribe.isAccessible()) {
          LifecycleState.FieldView fieldView = new LifecycleState.FieldView();
          fieldView.apiName = fieldDescribe.getName();
          fieldView.required = field.required;
          view.fields.add(fieldView);
        }
      }
      views.add(view);
    }
    return views;
  }

  private void addPending(
    List<LifecycleState> openStates,
    Map<String, LifecycleProcessConfig> configs,
    Schema.SObjectType objectType
  ) {
    if (openStates.isEmpty()) {
      return;
    }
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

  private LifecycleProcessConfig configOf(
    LifecycleState state,
    Map<String, LifecycleProcessConfig> configs
  ) {
    return configs.get(
      LifecycleProcessConfig.keyOf(state.processName, state.version)
    );
  }

  private LifecycleProcessConfig.Stage requireCurrentStage(
    LifecycleState state,
    Map<String, LifecycleProcessConfig> configs
  ) {
    LifecycleProcessConfig.Stage stage = configOf(state, configs)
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
