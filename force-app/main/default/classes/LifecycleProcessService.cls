/**
 * Encontra uma versão de processo e valida o JSON contra o objeto em que ela será usada.
 */
public with sharing class LifecycleProcessService implements ILifecycleProcessService {
  private final ILifecycleProcessSelector selector;

  /** Usa o selector padrão. */
  public LifecycleProcessService() {
    this(new LifecycleProcessSelector());
  }

  @TestVisible
  private LifecycleProcessService(ILifecycleProcessSelector selector) {
    this.selector = selector;
  }

  /** Devolve a única versão ativa do processo. */
  public LifecycleProcessConfig getActiveVersion(
    String processName,
    Schema.SObjectType objectType
  ) {
    List<LifecycleProcess__mdt> matches = new List<LifecycleProcess__mdt>();
    for (LifecycleProcess__mdt record : selector.selectByProcess(processName)) {
      if (record.IsActive__c) {
        matches.add(record);
      }
    }
    if (matches.isEmpty()) {
      throw new LifecycleConfigException(
        'Process "' +
          processName +
          '" has no active version. Mark one version as active.'
      );
    }
    if (matches.size() > 1) {
      throw new LifecycleConfigException(
        'Process "' +
          processName +
          '" has more than one active version: ' +
          joinDeveloperNames(matches) +
          '. Keep only one active.'
      );
    }
    return toConfig(matches[0], objectType);
  }

  /** Devolve uma versão específica, ativa ou não. */
  public LifecycleProcessConfig getVersion(
    String processName,
    Integer version,
    Schema.SObjectType objectType
  ) {
    return getVersions(
        new Map<String, Set<Integer>>{
          processName => new Set<Integer>{ version }
        },
        objectType
      )
      .get(LifecycleProcessConfig.keyOf(processName, version));
  }

  /** Devolve várias versões de uma vez, ativas ou não. */
  public Map<String, LifecycleProcessConfig> getVersions(
    Map<String, Set<Integer>> versionsByProcess,
    Schema.SObjectType objectType
  ) {
    Map<String, List<LifecycleProcess__mdt>> recordsByKey = new Map<String, List<LifecycleProcess__mdt>>();
    for (
      LifecycleProcess__mdt record : selector.selectByProcesses(
        versionsByProcess.keySet()
      )
    ) {
      String key = LifecycleProcessConfig.keyOf(
        record.Process__c,
        record.Version__c.intValue()
      );
      if (!recordsByKey.containsKey(key)) {
        recordsByKey.put(key, new List<LifecycleProcess__mdt>());
      }
      recordsByKey.get(key).add(record);
    }

    Map<String, LifecycleProcessConfig> configs = new Map<String, LifecycleProcessConfig>();
    for (String processName : versionsByProcess.keySet()) {
      for (Integer version : versionsByProcess.get(processName)) {
        String key = LifecycleProcessConfig.keyOf(processName, version);
        LifecycleProcess__mdt record = requireSingleVersion(
          recordsByKey.get(key),
          processName,
          version
        );
        configs.put(key, toConfig(record, objectType));
      }
    }
    return configs;
  }

  private LifecycleProcess__mdt requireSingleVersion(
    List<LifecycleProcess__mdt> matches,
    String processName,
    Integer version
  ) {
    if (matches == null) {
      throw new LifecycleConfigException(
        'Version ' +
          version +
          ' of process "' +
          processName +
          '" does not exist. Recreate the record for that version.'
      );
    }
    if (matches.size() > 1) {
      throw new LifecycleConfigException(
        'Process "' +
          processName +
          '" has more than one record with version ' +
          version +
          ': ' +
          joinDeveloperNames(matches) +
          '. Use a different number for each version.'
      );
    }
    return matches[0];
  }

  private LifecycleProcessConfig toConfig(
    LifecycleProcess__mdt record,
    Schema.SObjectType objectType
  ) {
    String prefix =
      'Process "' +
      record.Process__c +
      '", version ' +
      record.Version__c.intValue() +
      ': ';
    LifecycleProcessConfig config = parse(record.Configuration__c, prefix);
    if (config.stages == null || config.stages.isEmpty()) {
      throw new LifecycleConfigException(
        prefix + 'no stage is defined in the "stages" list.'
      );
    }

    List<String> errors = validateStages(config.stages, objectType);
    if (!errors.isEmpty()) {
      throw new LifecycleConfigException(prefix + String.join(errors, ' '));
    }
    config.processName = record.Process__c;
    config.version = record.Version__c.intValue();
    return config;
  }

  private LifecycleProcessConfig parse(String configuration, String prefix) {
    if (String.isBlank(configuration)) {
      throw new LifecycleConfigException(
        prefix + 'the Configuration (JSON) field is empty.'
      );
    }
    LifecycleProcessConfig config;
    try {
      config = (LifecycleProcessConfig) JSON.deserialize(
        configuration,
        LifecycleProcessConfig.class
      );
    } catch (JSONException e) {
      throw new LifecycleConfigException(
        prefix + 'the JSON is invalid. Details: ' + e.getMessage(),
        e
      );
    }
    // O texto "null" é um JSON válido, mas não gera objeto.
    return config ?? new LifecycleProcessConfig();
  }

  // Junta todos os erros, para o administrador corrigir tudo de uma vez.
  private List<String> validateStages(
    List<LifecycleProcessConfig.Stage> stages,
    Schema.SObjectType objectType
  ) {
    List<String> errors = new List<String>();
    Set<String> keys = new Set<String>();
    Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
    Map<String, Schema.SObjectField> objectFields = objectDescribe.fields.getMap();

    for (Integer i = 0; i < stages.size(); i++) {
      LifecycleProcessConfig.Stage stage = stages[i];
      if (String.isBlank(stage.key)) {
        errors.add('The stage at position ' + (i + 1) + ' has no "key".');
      } else if (!keys.add(stage.key)) {
        errors.add('The key "' + stage.key + '" is repeated.');
      }
      stage.blockOnPending = stage.blockOnPending ?? true;
      stage.fields = stage.fields ??
        new List<LifecycleProcessConfig.StageField>();

      String location =
        'in stage "' +
        (stage.key ?? String.valueOf(i + 1)) +
        '"';
      for (LifecycleProcessConfig.StageField field : stage.fields) {
        if (String.isBlank(field.apiName)) {
          errors.add('There is a field without "apiName" ' + location + '.');
        } else if (field.apiName.contains('.')) {
          errors.add(
            'The field "' +
              field.apiName +
              '" ' +
              location +
              ' is a relationship field. Use only fields of the object itself.'
          );
        } else if (!objectFields.containsKey(field.apiName.toLowerCase())) {
          errors.add(
            'The field "' +
              field.apiName +
              '" ' +
              location +
              ' does not exist on object ' +
              objectDescribe.getName() +
              '.'
          );
        } else {
          field.required = field.required ?? false;
        }
      }
    }
    return errors;
  }

  private String joinDeveloperNames(List<LifecycleProcess__mdt> records) {
    List<String> names = new List<String>();
    for (LifecycleProcess__mdt record : records) {
      names.add(record.DeveloperName);
    }
    return String.join(names, ', ');
  }
}
