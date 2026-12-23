import 'api.dart';
import 'offline_store.dart';
import '../models/appointment.dart';

class Appointments {
  final _api = Api.instance.client;

  Future<List<Appointment>> patientList() async => _parse(
    await OfflineStore.instance.readList(_api, '/patient/list-appointment'),
  );

  Future<List<Appointment>> doctorList(int status) async => _parse(
    await OfflineStore.instance.readList(_api, switch (status) {
      0 => '/doctor/list-appointment',
      2 => '/doctor/list-completed',
      _ => '/doctor/list-unAcpappointment',
    }),
    doctor: true,
  );

  Future<List<Appointment>?> cachedAppointments({
    required bool doctor,
    required int status,
  }) async {
    final path = doctor
        ? switch (status) {
            0 => '/doctor/list-appointment',
            2 => '/doctor/list-completed',
            _ => '/doctor/list-unAcpappointment',
          }
        : '/patient/list-appointment';
    final values = await OfflineStore.instance.cachedList(_api, path);
    return values == null ? null : _parse(values, doctor: doctor);
  }

  List<Appointment> _parse(List<dynamic> values, {bool doctor = false}) =>
      values
          .map(
            (value) => Appointment.fromJson(
              value as Map<String, dynamic>,
              doctor: doctor,
            ),
          )
          .toList();

  Future<BookingResult> create({
    required int doctorId,
    required String apTime,
    required String address,
    String? note,
  }) async {
    return OfflineStore.instance.book(
      _api,
      doctorId: doctorId,
      apTime: apTime,
      address: address,
      note: note,
    );
  }

  Future<void> statusAction(
    String path,
    int id, {
    Map<String, dynamic>? data,
  }) async {
    await _api.post('/$path/$id', data: data ?? {});
  }

  Future<List<Map<String, dynamic>>> doctors() async =>
      (await OfflineStore.instance.readList(
        _api,
        '/doctor/list',
      )).cast<Map<String, dynamic>>();

  Future<List<String>> availability(int doctorId, DateTime date) async {
    final response = await OfflineStore.instance.readList(
      _api,
      '/doctor/availability',
      queryParameters: {
        'doctorId': doctorId,
        'date':
            '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      },
    );
    return response.cast<String>();
  }

  Future<void> patientCancel(int id, String reason) async =>
      statusAction('patient/cancel-appointment', id, data: {'reason': reason});

  Future<Map<String, dynamic>> detail(int id, {required bool doctor}) async {
    final response = await _api.get<Map<String, dynamic>>(
      '/${doctor ? 'doctor' : 'patient'}/appointment/$id',
    );
    return response.data ?? const {};
  }

  Future<void> reschedule(int id, String apTime, {required bool doctor}) async {
    await _api.put(
      '/${doctor ? 'doctor' : 'patient'}/reschedule-appointment/$id',
      data: {'apTime': apTime},
    );
  }
}
