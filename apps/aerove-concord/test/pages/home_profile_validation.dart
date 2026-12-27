part of 'home_test.dart';

class _ProfileValidation extends ProfilesAction {
  final attempts = <String>[];
  FutureOr<String?> Function() validate = () => null;

  @override
  Future<String?> validateConfigWithData(List<int> data) async {
    attempts.add(String.fromCharCodes(data));
    return validate();
  }
}
