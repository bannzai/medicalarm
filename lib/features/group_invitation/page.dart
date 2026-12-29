import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/error/error_alert.dart';
import 'package:medicalarm/components/loading/loading.dart';
import 'package:medicalarm/components/sheet/full_screen_modal_bottom_sheet.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/group_invitation.dart';
import 'package:medicalarm/theme/form.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/invitation_code_validator.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';
import 'package:medicalarm/style/color.dart';

/// 招待コードを入力してグループに参加する画面。
///
/// 8 文字のコードを入力し、[acceptGroupInvitationProvider] で参加した上で、
/// 参加先を、所属グループの一覧に届くのを待つ対象 ([pendingJoinedGroupIDProvider]) にし、
/// 表示中グループ ([currentGroupIDProvider]) に切り替えて閉じる。
class GroupInvitationPage extends HookConsumerWidget {
  const GroupInvitationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invitationCode = useState('');
    final isLoading = useState(false);
    final acceptGroupInvitation = ref.watch(acceptGroupInvitationProvider);
    final canSubmit = isValidInvitationCode(invitationCode.value);

    Future<void> submit() async {
      if (isLoading.value) {
        return;
      }
      isLoading.value = true;
      // 参加の完了を待つ間にこの画面を閉じると ref は使えなくなる。参加は成立しているので、閉じた後も表示を切り替えられるよう先に取り出す。
      final pendingJoinedGroupIDNotifier = ref.read(pendingJoinedGroupIDProvider.notifier);
      final currentGroupIDNotifier = ref.read(currentGroupIDProvider.notifier);
      try {
        final groupID = await acceptGroupInvitation.call(invitationCode: invitationCode.value);
        pendingJoinedGroupIDNotifier.update(groupID);
        currentGroupIDNotifier.update(groupID);
        if (context.mounted) {
          Navigator.pop(context);
        }
      } catch (e) {
        if (context.mounted) {
          showErrorAlert(context, e.toString());
        }
      } finally {
        if (context.mounted) {
          isLoading.value = false;
        }
      }
    }

    return DraggableScrollableSheet(
      initialChildSize: 0.8,
      maxChildSize: 1.0,
      builder: (context, scrollController) {
        return GestureDetector(
          onTap: () {
            FocusScope.of(context).unfocus();
          },
          child: FormTheme(
            child: Scaffold(
              appBar: HorizontalSafeAreaAppBar(
                appBar: AppBar(
                  title: Text(L.joinGroup, style: const TextStyle(color: TextColor.main)),
                ),
              ),
              body: SafeArea(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(L.invitationCodeInputLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      TextFormField(
                        autofocus: true,
                        maxLength: 8,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [_UpperCaseTextInputFormatter()],
                        decoration: InputDecoration(hintText: L.invitationCodeInputHint, counterText: ''),
                        onChanged: (value) {
                          invitationCode.value = value;
                        },
                        onFieldSubmitted: (_) {
                          analytics.logEvent(name: 'group_invite_code_submitted');
                          if (canSubmit) {
                            submit();
                          }
                        },
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton(
                        onPressed: canSubmit
                            ? () {
                                analytics.logEvent(name: 'group_invite_join_pressed');
                                submit();
                              }
                            : null,
                        child: Loading(
                          isLoading: isLoading.value,
                          child: Text(L.join),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 入力文字を大文字化する。招待コードは大文字英数字（`ABCDEFGHJKMNPQRSTVWXY3456789`）のため。
class _UpperCaseTextInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

void showGroupInvitationForm(BuildContext context) {
  showFullScreenModalBottomSheet(
    context: context,
    builder: (context) => const GroupInvitationPage(),
  );
}
