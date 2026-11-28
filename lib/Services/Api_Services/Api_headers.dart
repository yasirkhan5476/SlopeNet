import 'package:slope_net/Services/LocalStorage/LocalStoargeInstance.dart';
import 'package:slope_net/Services/LocalStorage/LocalstorageKey.dart';

class ApiHeaders {
  static Map<String,String> HeaderwithApplication(){
    return  {'Content-Type':'application/json'};
  }
  static Map<String,String> HeaderwithTokenbearer(){
    return  {'Content-Type':'application/json',"Authorization":"Bearer ${LocalStorageInstance.GetData(key: LocalStorageKey.accessToken)}"};
  }
}