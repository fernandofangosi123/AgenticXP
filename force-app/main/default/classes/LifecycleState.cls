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
}
