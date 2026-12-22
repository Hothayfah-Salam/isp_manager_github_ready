/// The network the user opened from the home screen. Screens that offer a
/// network selector start on it, so everything is filtered to that network.
class ActiveNetwork {
  ActiveNetwork._();
  static int? id;
  static String name = '';
}
