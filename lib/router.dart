import 'package:go_router/go_router.dart';
import 'package:lego_app/auth_notifier.dart';
import 'package:lego_app/auth_page.dart';
import 'package:lego_app/navigation_page.dart';
import 'package:lego_app/tabs/dashboard/dashboard_page.dart';
import 'package:lego_app/tabs/scanner/scanner_page.dart';
import 'package:lego_app/tabs/sets/details/alt_builds/alt_build_page.dart';
import 'package:lego_app/tabs/sets/details/details_page.dart';
import 'package:lego_app/tabs/sets/lost_parts_page.dart';
import 'package:lego_app/tabs/sets/sets_page.dart';
import 'package:lego_app/tabs/settings/settings_page.dart';

final router = GoRouter(
  initialLocation: '/auth',
  refreshListenable: authNotifier,
  redirect: (context, state) {
    final isLoggedIn = authNotifier.isLoggedIn;
    final isAuthRoute = state.uri.path == '/auth';

    if (!isLoggedIn && !isAuthRoute) {
      return '/auth';
    }
    if (isLoggedIn && isAuthRoute) {
      return '/dashboard';
    }
    return null;
  },
  routes: [
    GoRoute(
      path: "/auth",
      builder: (_, _) {
        return const AuthPage();
      },
    ),
    StatefulShellRoute.indexedStack(
      builder: (_, _, navigationShell) {
        return NavigationPage(navShell: navigationShell);
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: "/dashboard",
              builder: (_, _) {
                return const DashboardPage();
              },
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: "/sets",
              builder: (_, _) {
                return const SetsPage();
              },
              routes: [
                GoRoute(
                  path: "lost",
                  builder: (_, _) => const LostPartsPage(),
                ),
                GoRoute(
                  path: "details/:setId",
                  builder: (_, state) {
                    final setId = state.pathParameters['setId']!;

                    return DetailsPage(setId: setId);
                  },
                  routes: [
                    GoRoute(
                      path: "alt-builds/:altBuildId",
                      builder: (_, state) => AltBuildPage(
                        setId: state.pathParameters['setId']!,
                        altBuildId: state.pathParameters['altBuildId']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: "/scanner",
              builder: (_, state) {
                return ScannerPage(
                  initialQuery: state.uri.queryParameters['q'],
                  lookupTrigger: state.extra,
                );
              },
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: "/settings",
              builder: (_, _) {
                // Return your settings page here
                return SettingsPage();
              },
            ),
          ],
        ),
      ],
    ),
  ],
);
