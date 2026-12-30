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
  /** Total de pendências, inclusive as de campos que o usuário não pode ler. */
  @AuraEnabled
  public Integer total = 0;

  /** Indica se há qualquer pendência, visível ou não. */
  public Boolean hasAny() {
    return total > 0;
  }

  /** Campo pendente visível para o usuário. */
  public class PendingField {
    @AuraEnabled
    public String apiName;
    @AuraEnabled
    public String label;
  }
}
