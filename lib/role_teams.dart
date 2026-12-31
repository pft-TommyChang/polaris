import 'package:flutter/foundation.dart';

import 'github_issues.dart';
import 'view_settings.dart';

/// Members of each role's teams (Setting → Teams): the toolbar's role
/// filter and the cards' Assignee check button. Loaded at launch, and again for
/// a role when its teams change; nothing on a plain refresh.
class RoleTeams extends ChangeNotifier {
  RoleTeams(this._github);

  final GitHubIssues _github;
  final _teams = <TeamRole, List<String>>{};
  final _members = <TeamRole, Set<String>>{};
  final _errors = <TeamRole, String>{};

  /// The teams last asked for, as "org/team-slug".
  List<String> teamsOf(TeamRole role) => _teams[role] ?? const [];

  /// Everyone in any of [role]'s teams, lowercase; null until loaded, or
  /// when any of its teams can't be read. All or nothing: someone missing
  /// would pass for not being in the role (and, for QA, get their issue
  /// assignees changed).
  Set<String>? members(TeamRole role) => _members[role];

  /// Why one of [role]'s teams couldn't be read, if one couldn't.
  String? error(TeamRole role) => _errors[role];

  /// Loads every role's teams from [settings] that aren't loaded yet, have
  /// changed, or failed last time.
  void use(ViewSettings settings) {
    for (final role in TeamRole.values) {
      final teams = settings.teamsFor(role);
      if (!listEquals(teams, _teams[role]) || _errors.containsKey(role)) {
        load(role, teams);
      }
    }
  }

  Future<void> load(TeamRole role, List<String> teams) async {
    _teams[role] = teams;
    _members.remove(role);
    _errors.remove(role);
    notifyListeners();
    final members = <String>{};
    String? error;
    // One request per team (each fits in a page of 100), side by side.
    await Future.wait([
      for (final team in teams)
        _github
            .teamMembers(team)
            .then(
              members.addAll,
              onError: (Object e) {
                error ??= switch (e) {
                  // The members list takes a repo or read:org token, which
                  // Polaris users have; what's left is the team itself, or
                  // not being in the organization (outside collaborators
                  // can't see its teams).
                  GitHubFailure(problem: GitHubProblem.noAccess) =>
                    "Can't read the members of $team. Check the team name in "
                        'Setting → Teams. Only members of the organization '
                        'can see its teams.',
                  GitHubFailure(:final summary, :final message) =>
                    '$team: $summary. $message',
                  _ => '$team: $e',
                };
              },
            ),
    ]);
    if (!listEquals(teams, _teams[role])) return; // changed meanwhile
    if (error case final error?) {
      _errors[role] = error;
    } else {
      _members[role] = members;
    }
    notifyListeners();
  }
}
