/**
 * Situação do Lifecycle de um registro, devolvida ao componente.
 */
public class LifecycleState {
  @AuraEnabled
  public Id recordId;
  @AuraEnabled
  public Id lifecycleId;
  @AuraEnabled
  public String processName;
  @AuraEnabled
  public Integer version;
  @AuraEnabled
  public Integer totalStages;
  @AuraEnabled
  public String currentStageKey;
  @AuraEnabled
  public String status;
  /** Registro fechado que nunca teve Lifecycle; os demais dados ficam vazios. */
  @AuraEnabled
  public Boolean isClosedWithoutLifecycle = false;
  /** Pendências do stage atual; nulo quando o Lifecycle não está em aberto. */
  @AuraEnabled
  public LifecyclePending pending;
  /** Aviso para mostrar na página, ou nulo. */
  @AuraEnabled
  public String warning;
  /** Indica se o usuário pode editar o registro de origem. */
  @AuraEnabled
  public Boolean canEdit = false;
  /** Stages da versão gravada, na ordem do processo; vazio quando não há Lifecycle. */
  @AuraEnabled
  public List<StageView> stages = new List<StageView>();
  /** Erro de configuração do processo, ou nulo. Quando preenchido, os demais dados ficam vazios. */
  @AuraEnabled
  public String configurationError;

  /** Stage como mostrado ao usuário. */
  public class StageView {
    @AuraEnabled
    public String key;
    @AuraEnabled
    public String label;
    @AuraEnabled
    public String icon;
    /** Indica se as pendências impedem o avanço. */
    @AuraEnabled
    public Boolean blockOnPending;
    /** Só os campos que o usuário pode ler. */
    @AuraEnabled
    public List<FieldView> fields = new List<FieldView>();
  }

  /** Campo mostrado em um stage. */
  public class FieldView {
    @AuraEnabled
    public String apiName;
    @AuraEnabled
    public Boolean required;
  }
}
