import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bumped by "Show app tour again" in Settings; the main frame listens and
/// starts the EcoWell AI tour.
final tourRequestProvider = NotifierProvider<TourRequest, int>(TourRequest.new);

class TourRequest extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}
