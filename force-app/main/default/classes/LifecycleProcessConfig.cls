/**
 * Versão de um processo de Lifecycle já validada. A ordem de `stages` é a sequência do processo.
 */
public class LifecycleProcessConfig {
  public String processName;
  public Integer version;
  public List<Stage> stages;

  /** Identifica uma versão, sem diferenciar maiúsculas no nome do processo, como no SOQL. */
  public static String keyOf(String processName, Integer version) {
    return processName?.toLowerCase() + '|' + version;
  }

  /** Devolve o stage com a key informada, ou nulo. */
  public Stage getStage(String key) {
    for (Stage stage : stages) {
      if (stage.key.equals(key)) {
        return stage;
      }
    }
    return null;
  }

  /** Devolve o stage seguinte ao informado, ou nulo se ele for o último. */
  public Stage getNextStage(Stage current) {
    for (Integer i = 0; i < stages.size() - 1; i++) {
      if (stages[i].key.equals(current.key)) {
        return stages[i + 1];
      }
    }
    return null;
  }

  /** Stage do processo, com os mesmos nomes de atributo do JSON. */
  public class Stage {
    public String key;
    public String label;
    public String icon;
    public Boolean blockOnPending;
    public List<StageField> fields;
  }

  /** Campo mostrado em um stage. */
  public class StageField {
    public String apiName;
    public Boolean required;
  }
}
