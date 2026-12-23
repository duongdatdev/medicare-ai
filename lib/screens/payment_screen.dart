import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/api.dart';
import '../theme/app_colors.dart';
import '../utils/formatters.dart';
import '../widgets/clinic_widgets.dart';
import '../widgets/payment_success.dart';

class PaymentScreen extends StatefulWidget {
  const PaymentScreen({required this.appointmentId, super.key});
  final int appointmentId;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  Map<String, dynamic> _data = {};
  Map<String, dynamic>? _qr;
  String? _paymentStatus;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  Timer? _poll;
  bool _refreshing = false;
  bool _justPaid = false;
  bool _visible = true;
  String? _method;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _visible = false;
        _poll?.cancel();
      },
      onResume: () {
        _visible = true;
        if (_paymentStatus == 'pending') _reload();
      },
    );
    _reload();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted || _refreshing || _justPaid) return;
    _poll?.cancel();
    setState(() => _refreshing = true);
    try {
      final response = await Api.instance.client.get<Map<String, dynamic>>(
        '/patient/appointment/${widget.appointmentId}',
        options: Options(receiveTimeout: const Duration(seconds: 10)),
      );
      if (!mounted) return;
      final wasPending = _paymentStatus == 'pending';
      _data = response.data ?? {};
      _paymentStatus = _data['paymentStatus'] as String? ?? _paymentStatus;
      if (_paymentStatus != 'pending' || _data['paymentMethod'] == 'cash') {
        _qr = null;
      } else if (_data.containsKey('qr')) {
        // Older servers only include the QR in the original payment response.
        _qr = _data['qr'] as Map<String, dynamic>?;
      }
      _justPaid = wasPending && _paymentStatus == 'paid';
      _error = null;
    } catch (error) {
      if (mounted) _error = formatApiError(error);
    } finally {
      _refreshing = false;
      if (mounted) {
        setState(() => _loading = false);
        if (_paymentStatus == 'pending' && _visible) {
          _poll = Timer(Duration(seconds: _error == null ? 3 : 10), _reload);
        }
      }
    }
  }

  Future<void> _pay(String method) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final response = await Api.instance.client.post<Map<String, dynamic>>(
        '/patient/appointment/${widget.appointmentId}/pay',
        data: {'method': method},
      );
      final qr = response.data?['qr'] as Map<String, dynamic>?;
      if (mounted) {
        setState(() {
          _method = method;
          _qr = qr;
          _paymentStatus = response.data?['paymentStatus'] as String?;
        });
      }
      await _reload();
    } catch (error) {
      if (mounted) setState(() => _error = formatApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _successScreen(BuildContext context) => PaymentSuccess(
    amount: (_data['payable'] as num?)?.toInt() ?? 0,
    method: _data['paymentMethod'] as String? ?? _method,
    onDone: () => Navigator.of(context).pop(true),
  );

  @override
  Widget build(BuildContext context) {
    final status = _paymentStatus ?? 'unpaid';
    if (_justPaid) return _successScreen(context);
    final statusTone = switch (status) {
      'paid' => BadgeTone.success,
      'pending' => BadgeTone.warning,
      _ => BadgeTone.danger,
    };
    final items =
        (_data['items'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const <Map<String, dynamic>>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Thanh toán hóa đơn')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ResponsiveCenter(
              maxWidth: 680,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Lịch khám #${widget.appointmentId}',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              StatusBadge(
                                label: paymentStatusLabel(status),
                                tone: statusTone,
                              ),
                            ],
                          ),
                          if (_data['insuranceCardNumber'] != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Thẻ BHYT: ${_data['insuranceCardNumber']}',
                              style: TextStyle(
                                color: AppColors.of(context).textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          const Divider(),
                          const SizedBox(height: 8),
                          if (_data['examFee'] != null)
                            KeyValueRow(
                              label: 'Phí khám',
                              value: formatVnd(_data['examFee']),
                            ),
                          for (final item in items)
                            KeyValueRow(
                              label:
                                  '${item['name']} ${item['bhytCovered'] == true ? '(BHYT)' : '(Tự trả)'}',
                              value: formatVnd(item['price']),
                            ),
                          if (_data['examFee'] != null || items.isNotEmpty)
                            const Divider(),
                          KeyValueRow(
                            label: 'Tổng hóa đơn',
                            value: formatVnd(_data['total']),
                          ),
                          KeyValueRow(
                            label: _data['insuranceRate'] != null
                                ? 'BHYT chi trả (${((_data['insuranceRate'] as num) * 100).round()}%)'
                                : 'BHYT chi trả',
                            value: _data['insuranceCovered'] == null
                                ? '—'
                                : '-${formatVnd(_data['insuranceCovered'])}',
                            valueColor: AppColors.of(context).successFg,
                          ),
                          const Divider(),
                          KeyValueRow(
                            label: status == 'paid'
                                ? 'Đã thanh toán'
                                : 'Cần thanh toán',
                            value: formatVnd(_data['payable']),
                            bold: true,
                            valueColor: AppColors.of(context).primaryDark,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (status == 'pending' && _qr == null) ...[
                    const SizedBox(height: 14),
                    ClinicBanner(
                      message: _data['paymentMethod'] == 'qr'
                          ? 'Chưa tải được mã QR. Hãy thử cập nhật trạng thái.'
                          : 'Đang chờ xác nhận thanh toán.',
                      tone: BadgeTone.warning,
                    ),
                  ] else if (status == 'unpaid') ...[
                    const SizedBox(height: 16),
                    const SectionHeader(
                      title: 'Chọn phương thức thanh toán',
                      subtitle: 'Thanh toán tại quầy hoặc chuyển khoản VietQR',
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _saving || _refreshing
                          ? null
                          : () => _pay('cash'),
                      icon: const Icon(Icons.payments_outlined),
                      label: const Text('Thanh toán tiền mặt'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _saving || _refreshing
                          ? null
                          : () => _pay('qr'),
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Chuyển khoản VietQR'),
                    ),
                  ],
                  if (status == 'pending' && _qr != null) ...[
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            const SectionHeader(
                              title: 'Quét mã VietQR để thanh toán',
                              subtitle: 'Giữ nguyên nội dung chuyển khoản để đối soát tự động',
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: AppColors.of(context).border,
                                ),
                              ),
                              child: QrImageView(
                                data: '${_qr!['payload']}',
                                size: 220,
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (_qr!['bankName'] != null)
                              KeyValueRow(
                                label: 'Ngân hàng',
                                value: '${_qr!['bankName']}',
                              ),
                            if (_qr!['accountNo'] != null)
                              KeyValueRow(
                                label: 'Số tài khoản',
                                value: '${_qr!['accountNo']}',
                              ),
                            if (_qr!['accountName'] != null &&
                                '${_qr!['accountName']}'.isNotEmpty)
                              KeyValueRow(
                                label: 'Chủ tài khoản',
                                value: '${_qr!['accountName']}',
                              ),
                            if (_qr!['amount'] != null)
                              KeyValueRow(
                                label: 'Số tiền',
                                value: formatVnd(_qr!['amount']),
                                bold: true,
                              ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.of(context).primarySoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Nội dung chuyển khoản: ${_qr!['content']}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.of(context)
                                            .primaryDark,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Sao chép nội dung',
                                    onPressed: () {
                                      Clipboard.setData(
                                        ClipboardData(
                                          text: '${_qr!['content']}',
                                        ),
                                      );
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Đã sao chép nội dung chuyển khoản',
                                          ),
                                        ),
                                      );
                                    },
                                    icon: Icon(
                                      Icons.copy_outlined,
                                      size: 18,
                                      color: AppColors.of(context).primaryDark,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    ClinicBanner(message: _error!, tone: BadgeTone.danger),
                  ],
                  const SizedBox(height: 14),
                  if (status == 'paid' && (_data['payable'] as num? ?? 0) > 0)
                    TextButton.icon(
                      onPressed: () => Navigator.of(
                        context,
                      ).push(MaterialPageRoute<bool>(builder: _successScreen)),
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('Xem lại xác nhận thanh toán'),
                    )
                  else if (status != 'paid')
                    TextButton.icon(
                      onPressed: _saving || _refreshing ? null : _reload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Cập nhật trạng thái'),
                    ),
                ],
              ),
            ),
    );
  }
}
