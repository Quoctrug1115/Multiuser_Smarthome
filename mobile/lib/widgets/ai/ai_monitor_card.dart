import 'package:flutter/material.dart';

import '../../models/smarthome_models.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../glass.dart';

/// Khối giám sát bất thường AI từ dữ liệu thực tế.
class AiMonitorCard extends StatelessWidget {
  final bool isDark;
  final bool isAdmin;
  final JsonMap? sensor;
  final double? liveTemp;
  final double? liveHumidity;
  final double activePowerWatt;
  final JsonList devices;
  final bool isAnalyzing;
  final bool isSimulating;
  final VoidCallback onAnalyze;
  final VoidCallback onSimulate;

  const AiMonitorCard({
    super.key,
    required this.isDark,
    required this.isAdmin,
    required this.sensor,
    required this.liveTemp,
    required this.liveHumidity,
    required this.activePowerWatt,
    required this.devices,
    required this.isAnalyzing,
    required this.isSimulating,
    required this.onAnalyze,
    required this.onSimulate,
  });

  @override
  Widget build(BuildContext context) {
    final cyan = AppColors.getPrimary(isDark);
    final green = AppColors.getPrimary(isDark);
    final amber = AppColors.getTextSecondary(isDark);

    return GlassCard(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.psychology, color: cyan, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Trợ lý & giám sát AI (Z-Score)',
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                // decoration: BoxDecoration(
                //   color: (wsConnected ? green : amber).withOpacity(
                //     0.16,
                //   ),
                //   borderRadius: BorderRadius.circular(20),
                //   border: Border.all(
                //     color: (wsConnected ? green : amber).withOpacity(
                //       0.5,
                //     ),
                //   ),
                // ),
                // child: Text(
                //   wsConnected ? 'LIVE MQTT' : 'ĐỒNG BỘ API',
                //   style: TextStyle(
                //     color: wsConnected ? green : amber,
                //     fontSize: 12,
                //     fontWeight: FontWeight.w600,
                //   ),
                // ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Text(
          //   'Phân tích trực tiếp luồng dữ liệu cảm biến thật và học thói quen điều khiển thiết bị của hộ gia đình.',
          //   style: TextStyle(
          //     color: AppColors.getTextSecondary(isDark),
          //     fontSize: 13,
          //     height: 1.4,
          //   ),
          // ),
          if (sensor != null) ...[
            const SizedBox(height: 8),
            Text(
              'Nguồn cảm biến: ${sensor!['name'] ?? sensor!['mqtt_topic']}',
              style: TextStyle(
                color: green,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          // Hàng chỉ số cảm biến thực tế đang đo
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _LiveMetricBox(
                    isDark: isDark,
                    label: 'Nhiệt độ',
                    value: liveTemp != null
                        ? '${liveTemp!.toStringAsFixed(1)}°C'
                        : '-- °C',
                    color: (liveTemp ?? 0) >= 45
                        ? AppColors.getDanger(isDark)
                        : amber,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _LiveMetricBox(
                    isDark: isDark,
                    label: 'Độ ẩm',
                    value: liveHumidity != null
                        ? '${liveHumidity!.toStringAsFixed(0)}%'
                        : '-- %',
                    color: cyan,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _LiveMetricBox(
                    isDark: isDark,
                    label: 'Công suất tải',
                    value: () {
                      final totalCap = devices
                          .map((e) => Device.fromJson(e))
                          .where((d) => d.deviceType.toLowerCase() != 'sensor')
                          .fold<double>(
                            0.0,
                            (sum, d) => sum + d.ratedPowerWatt,
                          );
                      final pct = totalCap > 0
                          ? ((activePowerWatt / totalCap) * 100).round()
                          : 0;
                      return '${activePowerWatt.toStringAsFixed(0)} W ($pct%)';
                    }(),
                    color: green,
                  ),
                ),
              ],
            ),
          ),
          if (isAdmin) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isAnalyzing ? null : onAnalyze,
                    icon: Icon(Icons.auto_awesome, size: 16, color: cyan),
                    label: Text(
                      isAnalyzing ? 'Đang quét...' : 'Quét gợi ý AI',
                      style: TextStyle(
                        color: cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: cyan.withOpacity(0.5)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (isSimulating || sensor == null)
                        ? null
                        : onSimulate,
                    icon: Icon(
                      Icons.bolt,
                      size: 16,
                      color: AppColors.getDanger(isDark),
                    ),
                    label: Text(
                      isSimulating ? 'Đang tính...' : 'Kiểm thử Z-Score',
                      style: TextStyle(
                        color: AppColors.getDanger(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: AppColors.getDanger(isDark).withOpacity(0.5),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Ô chỉ số đang đo.
class _LiveMetricBox extends StatelessWidget {
  final bool isDark;
  final String label;
  final String value;
  final Color color;

  const _LiveMetricBox({
    required this.isDark,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.getBackground(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
