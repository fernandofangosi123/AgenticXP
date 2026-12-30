/**
 * Identifica os campos obrigatórios que faltam em um stage.
 */
public with sharing class LifecyclePendingService implements ILifecyclePendingService {
  private static final String HIDDEN_FIELD_WARNING = 'This stage has pending information that you cannot view. Someone else needs to complete it.';

  /** Devolve as pendências de cada registro no stage informado. */
  public Map<Id, LifecyclePending> evaluate(
    Map<Id, LifecycleProcessConfig.Stage> stageByRecordId,
    Schema.SObjectType objectType
  ) {
    Map<Id, LifecyclePending> pendingByRecordId = new Map<Id, LifecyclePending>();
    Set<String> requiredFields = new Set<String>();
    for (Id recordId : stageByRecordId.keySet()) {
      pendingByRecordId.put(recordId, new LifecyclePending());
      requiredFields.addAll(requiredFieldsOf(stageByRecordId.get(recordId)));
    }
    if (requiredFields.isEmpty()) {
      return pendingByRecordId;
    }

    Map<String, Schema.DescribeFieldResult> describes = describeFields(
      requiredFields,
      objectType
    );
    for (
      SObject record : new SourceRecordSelector(objectType)
        .selectFieldValues(stageByRecordId.keySet(), requiredFields)
    ) {
      LifecyclePending pending = pendingByRecordId.get(record.Id);
      for (
        String fieldName : requiredFieldsOf(stageByRecordId.get(record.Id))
      ) {
        if (isPending(record.get(fieldName))) {
          addField(pending, describes.get(fieldName));
        }
      }
    }
    return pendingByRecordId;
  }

  // Zero conta como preenchido; um checkbox precisa estar marcado.
  @TestVisible
  private static Boolean isPending(Object value) {
    if (value instanceof String) {
      return String.isBlank((String) value);
    }
    return value == null || value == false;
  }

  private Set<String> requiredFieldsOf(LifecycleProcessConfig.Stage stage) {
    Set<String> fieldNames = new Set<String>();
    for (LifecycleProcessConfig.StageField field : stage.fields) {
      if (field.required) {
        fieldNames.add(field.apiName.toLowerCase());
      }
    }
    return fieldNames;
  }

  private Map<String, Schema.DescribeFieldResult> describeFields(
    Set<String> fieldNames,
    Schema.SObjectType objectType
  ) {
    Map<String, Schema.SObjectField> objectFields = objectType.getDescribe()
      .fields.getMap();
    Map<String, Schema.DescribeFieldResult> describes = new Map<String, Schema.DescribeFieldResult>();
    for (String fieldName : fieldNames) {
      describes.put(fieldName, objectFields.get(fieldName).getDescribe());
    }
    return describes;
  }

  // O nome de um campo sem acesso de leitura nunca sai do servidor.
  private void addField(
    LifecyclePending pending,
    Schema.DescribeFieldResult fieldDescribe
  ) {
    pending.total++;
    if (!fieldDescribe.isAccessible()) {
      pending.hiddenFieldWarning = HIDDEN_FIELD_WARNING;
      return;
    }
    LifecyclePending.PendingField field = new LifecyclePending.PendingField();
    field.apiName = fieldDescribe.getName();
    field.label = fieldDescribe.getLabel();
    pending.fields.add(field);
  }
}
