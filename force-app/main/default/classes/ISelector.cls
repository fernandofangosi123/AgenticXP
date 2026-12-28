/**
 * Contrato de todo selector: uma classe por objeto, única responsável pelas consultas a ele.
 */
public interface ISelector {
  Schema.SObjectType getSObjectType();
  List<SObject> selectById(Set<Id> recordIds);
}
