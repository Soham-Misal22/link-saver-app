import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../theme/colors.dart'; // Assuming this exists based on main.dart

class UserGrowthChart extends StatefulWidget {
  const UserGrowthChart({super.key});

  @override
  State<UserGrowthChart> createState() => _UserGrowthChartState();
}

class _UserGrowthChartState extends State<UserGrowthChart> {
  bool _isLoading = true;
  String? _errorMessage;
  List<DateTime> _signupDates = [];

  // Prepared data for chart: index 0..5 (last 6 months) -> count
  List<int> _monthlyCounts = List.filled(6, 0);
  double _maxY = 0;

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    try {
      final supabase = Supabase.instance.client;
      
      // Calculate start date (6 months ago from 1st of current month to capture full window)
      final now = DateTime.now();
      // Go back 5 months from current, so we have [month-5, ..., current_month] = 6 months
      final startDate = DateTime(now.year, now.month - 5, 1);
      
      final response = await supabase
          .from('user_mapping')
          .select('created_at')
          .gte('created_at', startDate.toIso8601String());

      final List<dynamic> data = response as List<dynamic>;
      _signupDates = data
          .map((e) => DateTime.tryParse(e['created_at'].toString()))
          .whereType<DateTime>()
          .toList();

      _processData();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Failed to load data: $e';
          _isLoading = false;
        });
      }
    }
  }

  void _processData() {
    final now = DateTime.now();
    // Reset counts
    _monthlyCounts = List.filled(6, 0);

    for (final date in _signupDates) {
      // Calculate month difference
      // diff = 0 means current month
      // diff = 1 means last month, etc.
      // We want x-axis 0..5 where 0 is 5 months ago, 5 is current
      // So: index = 5 - diff
      
      final diff = (now.year - date.year) * 12 + (now.month - date.month);
      if (diff >= 0 && diff < 6) {
        final index = 5 - diff;
        _monthlyCounts[index]++;
      }
    }

    // Determine Y-axis max
    int max = 0;
    for (final c in _monthlyCounts) {
      if (c > max) max = c;
    }
    _maxY = max.toDouble();
    // Add some padding
    if (_maxY == 0) _maxY = 5; // Default scale if no users
    else _maxY = _maxY * 1.2;

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: AppColors.card, // Using app theme color
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'User Growth (Last 6 Months)',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 250,
              child: _buildContent(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return Center(
          child: Text(_errorMessage!,
              style: const TextStyle(color: Colors.red)));
    }

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: _maxY / 5, 
          getDrawingHorizontalLine: (value) {
            return FlLine(
              color: AppColors.divider.withValues(alpha: 0.5),
              strokeWidth: 1,
            );
          },
        ),
        titlesData: FlTitlesData(
          show: true,
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 30,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= 6) return const SizedBox.shrink();
                
                final now = DateTime.now();
                // index 5 is current month -> diff 0
                // index 0 is 5 months ago -> diff 5
                final diff = 5 - index;
                final date = DateTime(now.year, now.month - diff, 1);
                
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    DateFormat('MMM').format(date),
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: (_maxY / 5) > 0 ? (_maxY / 5).floorToDouble() : 1,
              reservedSize: 40,
              getTitlesWidget: (value, meta) {
                if (value == 0 && _monthlyCounts.every((c) => c == 0)) return const Text('0');
                if (value % 1 != 0) return const SizedBox.shrink(); // Hide clean decimals
                return Text(
                  value.toInt().toString(),
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                );
              },
            ),
          ),
        ),
        borderData: FlBorderData(
          show: true,
          border: const Border(
            bottom: BorderSide(color: AppColors.divider, width: 1),
            left: BorderSide(color: Colors.transparent),
            right: BorderSide(color: Colors.transparent),
            top: BorderSide(color: Colors.transparent),
          ),
        ),
        minX: 0,
        maxX: 5,
        minY: 0,
        maxY: _maxY,
        lineBarsData: [
          LineChartBarData(
            spots: List.generate(6, (index) {
              return FlSpot(index.toDouble(), _monthlyCounts[index].toDouble());
            }),
            isCurved: true,
            color: const Color(0xFF6E8EF5), // Primary blue
            barWidth: 4,
            isStrokeCapRound: true,
            preventCurveOverShooting: true, // CRITICAL Requirement
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, percent, barData, index) {
                return FlDotCirclePainter(
                  radius: 4,
                  color: const Color(0xFF6E8EF5),
                  strokeWidth: 2,
                  strokeColor: Colors.white,
                );
              },
            ),
            belowBarData: BarAreaData(
              show: true,
              color: const Color(0xFF6E8EF5).withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}
