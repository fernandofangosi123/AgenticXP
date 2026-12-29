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
    List<Lifecycle_Process__mdt> matches = new List<Lifecycle_Process__mdt>();
    for (
      Lifecycle_Process__mdt record : selector.selectByProcess(processName)
    ) {
      if (record.Is_Active__c) {
        matches.add(record);
      }
    }
    if (matches.isEmpty()) {
      throw new LifecycleConfigException(
        'O processo "' +
          processName +
          '" não tem versão ativa. Marque uma versão como ativa.'
      );
    }
    if (matches.size() > 1) {
      throw new LifecycleConfigException(
        'O processo "' +
          processName +
          '" tem mais de uma versão ativa: ' +
          joinDeveloperNames(matches) +
          '. Deixe só uma ativa.'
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
    List<Lifecycle_Process__mdt> matches = new List<Lifecycle_Process__mdt>();
    for (
      Lifecycle_Process__mdt record : selector.selectByProcess(processName)
    ) {
      if (record.Version__c == version) {
        matches.add(record);
      }
    }
    if (matches.isEmpty()) {
      throw new LifecycleConfigException(
        'A versão ' +
          version +
          ' do processo "' +
          processName +
          '" não existe. Recrie o registro dessa versão.'
      );
    }
    if (matches.size() > 1) {
      throw new LifecycleConfigException(
        'O processo "' +
          processName +
          '" tem mais de um registro com a versão ' +
          version +
          ': ' +
          joinDeveloperNames(matches) +
          '. Use um número diferente em cada versão.'
      );
    }
    return toConfig(matches[0], objectType);
  }

  private LifecycleProcessConfig toConfig(
    Lifecycle_Process__mdt record,
    Schema.SObjectType objectType
  ) {
    String prefix =
      'Processo "' +
      record.Process__c +
      '", versão ' +
      record.Version__c.intValue() +
      ': ';
    LifecycleProcessConfig config = parse(record.Configuration__c, prefix);
    if (config.stages == null || config.stages.isEmpty()) {
      throw new LifecycleConfigException(
        prefix + 'nenhum stage foi definido na lista "stages".'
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
        prefix + 'o campo Configuração (JSON) está vazio.'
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
        prefix + 'o JSON é inválido. Detalhe: ' + e.getMessage(),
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
        errors.add('O stage na posição ' + (i + 1) + ' está sem "key".');
      } else if (!keys.add(stage.key)) {
        errors.add('A key "' + stage.key + '" está repetida.');
      }
      stage.blockOnPending = stage.blockOnPending ?? true;
      stage.fields = stage.fields ??
        new List<LifecycleProcessConfig.StageField>();

      String location =
        'no stage "' +
        (stage.key ?? String.valueOf(i + 1)) +
        '"';
      for (LifecycleProcessConfig.StageField field : stage.fields) {
        if (String.isBlank(field.apiName)) {
          errors.add('Há um campo sem "apiName" ' + location + '.');
        } else if (field.apiName.contains('.')) {
          errors.add(
            'O campo "' +
              field.apiName +
              '" ' +
              location +
              ' é de relacionamento. Use só campos do próprio objeto.'
          );
        } else if (!objectFields.containsKey(field.apiName.toLowerCase())) {
          errors.add(
            'O campo "' +
              field.apiName +
              '" ' +
              location +
              ' não existe no objeto ' +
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

  private String joinDeveloperNames(List<Lifecycle_Process__mdt> records) {
    List<String> names = new List<String>();
    for (Lifecycle_Process__mdt record : records) {
      names.add(record.DeveloperName);
    }
    return String.join(names, ', ');
  }
}
