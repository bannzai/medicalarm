import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:medicalarm/components/button/inquiry.dart';
import 'package:medicalarm/components/button/user_delete.dart';
import 'package:medicalarm/features/account_link/tiles.dart';
import 'package:medicalarm/features/feature_request/page.dart';
import 'package:medicalarm/features/group_list/page.dart';
import 'package:medicalarm/features/settings/components/debug_default_group_clear_tile.dart';
import 'package:medicalarm/features/settings/components/debug_sign_in_anonymously_timeout_tile.dart';
import 'package:medicalarm/features/settings/components/local_notifications.dart';
import 'package:medicalarm/features/settings/components/premium_introduction.dart';
import 'package:medicalarm/features/settings/components/section.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';

class SettingPage extends StatelessWidget {
  const SettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: HorizontalSafeAreaAppBar(
        appBar: AppBar(
          title: Text(L.settings),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              SettingSectionTitle(text: L.premiumPlan, children: const [
                PremiumIntroduction(),
                _Divider(),
              ]),
              SettingSectionTitle(text: L.groups, children: [
                ListTile(
                  title: Text(
                    L.groupManagement,
                    style: const TextStyle(
                      fontWeight: FontWeight.w300,
                      fontSize: 16,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    analytics.logEvent(name: 'settings_group_mgmt_tapped');
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const GroupListPage()),
                    );
                  },
                ),
              ]),
              SettingSectionTitle(text: L.accountLink, children: const [
                AccountLinkTiles(),
              ]),
              SettingSectionTitle(text: L.aboutApp, children: [
                ListTile(
                    title: Text(
                      L.termsOfService,
                      style: const TextStyle(
                        fontWeight: FontWeight.w300,
                        fontSize: 16,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      analytics.logEvent(name: 'did_select_terms_of_service', parameters: {});
                      launchUrl(Uri.parse('https://bannzai.github.io/medicalarm/Terms'), mode: LaunchMode.externalApplication);
                    }),
                const _Divider(),
                ListTile(
                  title: Text(
                    L.privacyPolicy,
                    style: const TextStyle(
                      fontWeight: FontWeight.w300,
                      fontSize: 16,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    analytics.logEvent(name: 'did_select_privacy_policy', parameters: {});
                    launchUrl(Uri.parse('https://bannzai.github.io/medicalarm/PrivacyPolicy'), mode: LaunchMode.externalApplication);
                  },
                ),
                const _Divider(),
                ListTile(
                    title: Text(
                      L.specifiedCommercialTransactionAct,
                      style: const TextStyle(
                        fontWeight: FontWeight.w300,
                        fontSize: 16,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      analytics.logEvent(name: 'did_select_scta', parameters: {});
                      launchUrl(Uri.parse('https://bannzai.github.io/medicalarm/SpecifiedCommercialTransactionAct'),
                          mode: LaunchMode.externalApplication);
                    }),
                const _Divider(),
                ListTile(
                  title: Text(
                    L.ossLicense,
                    style: const TextStyle(
                      fontWeight: FontWeight.w300,
                      fontSize: 16,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    analytics.logEvent(name: 'settings_oss_license_tapped');
                    final packageInfo = await PackageInfo.fromPlatform();
                    if (!context.mounted) {
                      return;
                    }
                    // 一覧の中身は flutter build がパッケージの LICENSE から生成する NOTICES を LicenseRegistry が読むため、依存関係の増減に自動で追従する
                    showLicensePage(
                      context: context,
                      applicationName: packageInfo.appName,
                      applicationVersion: packageInfo.version,
                    );
                  },
                ),
                const _Divider(),
                ListTile(
                  title: Text(
                    L.featureRequestTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w300,
                      fontSize: 16,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    analytics.logEvent(name: 'did_select_feature_request');
                    showFeatureRequestForm(context);
                  },
                ),
                const _Divider(),
                ListTile(
                  title: Text(
                    L.inquiry,
                    style: const TextStyle(
                      fontWeight: FontWeight.w300,
                      fontSize: 16,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    analytics.logEvent(name: 'settings_inquiry_tapped');
                    inquiry();
                  },
                ),
              ]),
              if (kDebugMode) ...[
                const DeleteUserButton(),
                const DebugDefaultGroupClearTile(),
                const DebugSignInAnonymouslyTimeoutTile(),
              ],
              const SettingSectionTitle(text: 'DEBUG', children: [
                LocalNotifications(),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 15, right: 15),
      child: Container(
        height: 1,
        color: AppColors.border,
      ),
    );
  }
}
