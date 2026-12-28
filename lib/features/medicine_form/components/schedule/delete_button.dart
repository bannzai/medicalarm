import 'package:flutter/material.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';

class MedicineScheduleDeleteButton extends StatelessWidget {
  const MedicineScheduleDeleteButton({
    super.key,
    required this.schedules,
    required this.schedule,
  });

  final ValueNotifier<List<MedicationSchedule>> schedules;
  final MedicationSchedule schedule;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: L.deleteMedicationSchedule,
      onPressed: () {
        analytics.logEvent(name: 'med_schedule_delete_pressed');
        schedules.value = schedules.value.where((element) => element != schedule).toList();
      },
      icon: const Icon(Icons.delete),
    );
  }
}
