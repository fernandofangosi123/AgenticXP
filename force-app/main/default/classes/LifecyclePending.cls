/**
 * Pendências do stage atual, sem expor os campos que o usuário não pode ler.
 */
public class LifecyclePending {
  /** Campos pendentes que o usuário pode ler, na ordem do stage. */
  @AuraEnabled
  public List<PendingField> fields = new List<PendingField>();
  /** Aviso genérico quando falta algum campo que o usuário não pode ler, ou nulo. */
  @AuraEnabled
  public String hiddenFieldWarning;

  /** Indica se há qualquer pendência, visível ou não. */
  public Boolean hasAny() {
    return !fields.isEmpty() || hiddenFieldWarning != null;
  }

  /** Campo pendente visível para o usuário. */
  public class PendingField {
    @AuraEnabled
    public String apiName;
    @AuraEnabled
    public String label;
  }
}
