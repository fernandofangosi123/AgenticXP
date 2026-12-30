/**
 * Consultas aos registros de origem, de qualquer objeto que use o Lifecycle.
 */
public with sharing class SourceRecordSelector implements ISelector {
  // Objetos em que um registro fechado não inicia um Lifecycle.
  private static final Set<Schema.SObjectType> CLOSABLE_TYPES = new Set<Schema.SObjectType>{
    Case.SObjectType,
    Opportunity.SObjectType
  };

  private final Schema.SObjectType objectType;

  /** Define o objeto de origem que será consultado. */
  public SourceRecordSelector(Schema.SObjectType objectType) {
    this.objectType = objectType;
  }

  /** Objeto consultado por este selector. */
  public Schema.SObjectType getSObjectType() {
    return objectType;
  }

  /** Devolve só os registros que o usuário pode ler. */
  public List<SObject> selectById(Set<Id> recordIds) {
    if (!objectType.getDescribe().isAccessible()) {
      return new List<SObject>();
    }
    return selectIds('', recordIds, AccessLevel.USER_MODE);
  }

  /** Devolve os IDs dos registros que o usuário pode editar. Aceita até 200 por chamada. */
  public Set<Id> selectEditableIds(Set<Id> recordIds) {
    Set<Id> editableIds = new Set<Id>();
    if (!objectType.getDescribe().isUpdateable()) {
      return editableIds;
    }
    for (UserRecordAccess access : [
      SELECT RecordId, HasEditAccess
      FROM UserRecordAccess
      WHERE UserId = :UserInfo.getUserId() AND RecordId IN :recordIds
      WITH USER_MODE
    ]) {
      if (access.HasEditAccess) {
        editableIds.add(access.RecordId);
      }
    }
    return editableIds;
  }

  /** Devolve os IDs dos Cases e das Opportunities que estão fechados. */
  public Set<Id> selectClosedIds(Set<Id> recordIds) {
    if (!CLOSABLE_TYPES.contains(objectType)) {
      return new Set<Id>();
    }
    // System mode: a regra vale também para quem não tem acesso ao campo IsClosed.
    return new Map<Id, SObject>(
        selectIds(' AND IsClosed = TRUE', recordIds, AccessLevel.SYSTEM_MODE)
      )
      .keySet();
  }

  /**
   * Devolve os valores dos campos em system mode, inclusive dos que o usuário não pode ler. Quem chama
   * deve conferir antes a leitura dos registros e não pode expor os valores.
   */
  public List<SObject> selectFieldValues(
    Set<Id> recordIds,
    Set<String> fieldNames
  ) {
    Map<String, Schema.SObjectField> objectFields = objectType.getDescribe()
      .fields.getMap();
    Set<String> columns = new Set<String>();
    for (String fieldName : fieldNames) {
      // Só entram na consulta nomes que existem no objeto.
      columns.add(objectFields.get(fieldName).getDescribe().getName());
    }
    columns.remove('Id');
    // System mode: a pendência existe mesmo quando o usuário não pode ver o campo.
    return selectColumns(columns, '', recordIds, AccessLevel.SYSTEM_MODE);
  }

  // O nome do objeto vem do describe e o filtro é fixo: nada é digitado pelo usuário.
  private List<SObject> selectIds(
    String extraFilter,
    Set<Id> recordIds,
    AccessLevel level
  ) {
    return selectColumns(new Set<String>(), extraFilter, recordIds, level);
  }

  private List<SObject> selectColumns(
    Set<String> extraColumns,
    String extraFilter,
    Set<Id> recordIds,
    AccessLevel level
  ) {
    List<String> columns = new List<String>{ 'Id' };
    columns.addAll(extraColumns);
    return Database.queryWithBinds(
      'SELECT ' +
        String.escapeSingleQuotes(String.join(columns, ', ')) +
        ' FROM ' +
        String.escapeSingleQuotes(objectType.getDescribe().getName()) +
        ' WHERE Id IN :recordIds' +
        extraFilter,
      new Map<String, Object>{ 'recordIds' => recordIds },
      level
    );
  }
}
