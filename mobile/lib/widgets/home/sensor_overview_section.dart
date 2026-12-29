import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import 'icon_orb.dart';
import '../glass.dart';

class SensorOverviewSection extends StatelessWidget {
  final double? temperature;
  final double? humidity;
  final int? lux;
  final bool? motion;
  final double totalWatt;
  final bool isDark;

  const SensorOverviewSection({
    super.key,
    required this.temperature,
    required this.humidity,
    required this.lux,
    required this.motion,
    this.totalWatt = 0.0,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final danger = AppColors.getDanger(isDark);

    return Column(
      children: [
        _row([
          _tile(
            Icons.thermostat,
            'Nhiệt độ',
            temperature != null
                ? '${temperature!.toStringAsFixed(1)}°C'
                : '--°C',
            valueColor: (temperature ?? 0) > 35 ? danger : null,
          ),
          _tile(
            Icons.water_drop_outlined,
            'Độ ẩm',
            humidity != null ? '${humidity!.toStringAsFixed(0)}%' : '--%',
          ),
        ]),
        const SizedBox(height: 10),
        _row([
          _tile(
            Icons.light_mode_outlined,
            'Ánh sáng',
            lux != null ? '$lux lx' : '-- lx',
          ),
          _tile(
            Icons.directions_walk,
            'Chuyển động',
            motion == null
                ? 'Chưa kết nối'
                : (motion! ? 'Có người' : 'An toàn'),
            valueColor: motion == true ? danger : null,
            isText: true,
          ),
        ]),
        const SizedBox(height: 10),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
          decoration: AppColors.getCard(isDark),
          child: Row(
            children: [
              IconOrb(icon: Icons.bolt, isDark: isDark),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Tổng công suất đang tải',
                  style: TextStyle(
                    color: AppColors.getTextSecondary(isDark),
                    fontSize: 13,
                  ),
                ),
              ),
              Text(
                '${totalWatt.toStringAsFixed(0)} W',
                style: TextStyle(
                  color: AppColors.getTextPrimary(isDark),
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(List<Widget> tiles) {
    return Row(
      children: [
        Expanded(child: tiles[0]),
        const SizedBox(width: 10),
        Expanded(child: tiles[1]),
      ],
    );
  }

  Widget _tile(
    IconData icon,
    String label,
    String value, {
    Color? valueColor,
    bool isText = false,
  }) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      decoration: AppColors.getCard(isDark),
      child: Row(
        children: [
          IconOrb(icon: icon, isDark: isDark),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.getTextSecondary(isDark),
                    fontSize: 13,
                  ),
                ),
                SizedBox(
                  height: 30,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: TextStyle(
                        color: valueColor ?? AppColors.getTextPrimary(isDark),
                        fontSize: isText ? 16 : 22,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
