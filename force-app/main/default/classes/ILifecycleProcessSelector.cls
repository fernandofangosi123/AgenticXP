/**
 * Consultas às versões dos processos de Lifecycle.
 */
public interface ILifecycleProcessSelector {
  /** Devolve todas as versões do processo, ativas ou não. */
  List<LifecycleProcess__mdt> selectByProcess(String processName);
  /** Devolve todas as versões dos processos, ativas ou não. */
  List<LifecycleProcess__mdt> selectByProcesses(Set<String> processNames);
}
