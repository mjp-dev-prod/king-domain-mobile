import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:king_domain/core/theme/app_theme.dart';
import 'package:king_domain/data/api_client.dart';
import 'package:king_domain/data/models/identity.dart';
import 'package:king_domain/presentation/providers/auth_provider.dart';
import 'package:king_domain/presentation/providers/identity_provider.dart';
import 'package:king_domain/presentation/screens/profile/school_email_screen.dart';

class _Auth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(loading: false, user: AuthUser(id: 'u1', email: 'ada@gmail.com', role: 'talent', fullName: 'Ada Obi', emailVerified: true));
}

const _student = EducationLine(kind: EducationKind.student, school: 'UNILAG');
const _none = SchoolEmailState(educationIsStudent: true);

/// Stands in for the server: each action changes what /users/me would return, then re-reads it like the real one.
class _Server {
  AboutYou about;
  ApiException? failNext;
  final calls = <String>[];
  _Server(this.about);
}

class _Actions extends IdentityActions {
  final Ref ref;
  final _Server server;
  _Actions(this.ref, this.server) : super(ref);

  void _maybeFail() {
    final e = server.failNext;
    server.failNext = null;
    if (e != null) throw e;
  }

  @override
  Future<void> sendSchoolEmailCode(String email) async {
    server.calls.add('send $email');
    _maybeFail();
    final st = server.about.schoolEmail!;
    server.about = AboutYou(education: _student, schoolEmail: SchoolEmailState(address: st.address, confirmedAt: st.confirmedAt, expiresAt: st.expiresAt, expired: st.expired, pending: email, educationIsStudent: true));
    ref.invalidate(aboutYouProvider);
  }

  @override
  Future<void> confirmSchoolEmail(String code) async {
    server.calls.add('confirm $code');
    _maybeFail();
    final st = server.about.schoolEmail!;
    server.about = AboutYou(education: _student, studentConfirmed: true, schoolEmail: SchoolEmailState(address: st.pending, confirmedAt: DateTime.utc(2026, 12, 15), expiresAt: DateTime.utc(2027, 12, 15), educationIsStudent: true));
    ref.invalidate(aboutYouProvider);
  }

  @override
  Future<void> removeSchoolEmail() async {
    server.calls.add('remove');
    server.about = const AboutYou(education: _student, schoolEmail: _none);
    ref.invalidate(aboutYouProvider);
  }
}

Widget _app(_Server server) => ProviderScope(
  overrides: [
    authProvider.overrideWith(_Auth.new),
    aboutYouProvider.overrideWith((ref) async => server.about),
    identityActionsProvider.overrideWith((ref) => _Actions(ref, server)),
  ],
  child: MaterialApp(theme: AppTheme.theme, home: const SchoolEmailScreen()),
);

extension on WidgetTester {
  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await pump(const Duration(milliseconds: 200));
    }
  }
}

void main() {
  testWidgets('asks to set education to Student first', (t) async {
    await t.pumpWidget(_app(_Server(const AboutYou(education: EducationLine(kind: EducationKind.graduate), schoolEmail: SchoolEmailState()))));
    await t.settle();
    expect(find.text('First set your education to Student'), findsOneWidget);
    expect(find.text('Change your education'), findsOneWidget);
    expect(find.text('School email'), findsNothing);
  });

  testWidgets('sends a code to the school email, then confirms it; the address is the talent\'s alone', (t) async {
    final server = _Server(const AboutYou(education: _student, schoolEmail: _none));
    await t.pumpWidget(_app(server));
    await t.settle();
    await t.enterText(find.byType(TextField).first, 'ada@unilag.edu.ng');
    await t.tap(find.text('Send the code'));
    await t.settle();
    expect(server.calls, ['send ada@unilag.edu.ng']);
    expect(find.textContaining('We sent a 6-digit code to ada@unilag.edu.ng'), findsOneWidget);

    await t.tap(find.text('Confirm'));
    await t.settle();
    expect(find.text('Enter the 6-digit code from the email.'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '123456');
    await t.tap(find.text('Confirm'));
    await t.settle();
    expect(server.calls.last, 'confirm 123456');
    expect(find.text('Your school email'), findsOneWidget);
    expect(find.textContaining('only you see this'), findsOneWidget);
    expect(find.textContaining('Clients see Confirmed student until 15 December 2027'), findsOneWidget);
  });

  testWidgets("shows the server's reason when the address is not a school email", (t) async {
    final server = _Server(const AboutYou(education: _student, schoolEmail: _none))
      ..failNext = ApiException("That doesn't look like a school email. Use the address your school gave you, for example one ending in .edu.ng.", 400);
    await t.pumpWidget(_app(server));
    await t.settle();
    await t.enterText(find.byType(TextField).first, 'ada@gmail.com');
    await t.tap(find.text('Send the code'));
    await t.settle();
    expect(find.textContaining("That doesn't look like a school email."), findsOneWidget);
  });

  testWidgets('asks to confirm again when the 12 months have run out', (t) async {
    final server = _Server(AboutYou(education: _student, schoolEmail: SchoolEmailState(address: 'ada@unilag.edu.ng', confirmedAt: DateTime.utc(2025, 11, 1), expiresAt: DateTime.utc(2026, 11, 1), expired: true, educationIsStudent: true)));
    await t.pumpWidget(_app(server));
    await t.settle();
    expect(find.text('Your confirmation has run out'), findsOneWidget);
    await t.tap(find.text('Send a new code'));
    await t.settle();
    expect(server.calls, ['send ada@unilag.edu.ng'], reason: 'the same address, prefilled');
    await t.pump(const Duration(seconds: 6)); // the toast's timer
  });

  testWidgets('removes the school email after asking', (t) async {
    final server = _Server(AboutYou(education: _student, studentConfirmed: true, schoolEmail: SchoolEmailState(address: 'ada@unilag.edu.ng', confirmedAt: DateTime.utc(2026, 12, 15), expiresAt: DateTime.utc(2027, 12, 15), educationIsStudent: true)));
    await t.pumpWidget(_app(server));
    await t.settle();
    await t.tap(find.text('Remove school email'));
    await t.settle();
    expect(find.text('Remove your school email?'), findsOneWidget);
    await t.tap(find.text('Remove'));
    await t.settle();
    expect(server.calls, ['remove']);
    expect(find.text('Send the code'), findsOneWidget);
    await t.pump(const Duration(seconds: 6)); // the toast's timer
  });

  test('the profile line follows the state', () {
    expect(schoolEmailStatus(const AboutYou(schoolEmail: SchoolEmailState())), 'Set your education to Student first');
    expect(schoolEmailStatus(const AboutYou(schoolEmail: _none)), 'Not confirmed · add your school email');
    expect(schoolEmailStatus(const AboutYou(studentConfirmed: true, schoolEmail: SchoolEmailState(address: 'a@ui.edu.ng', educationIsStudent: true))), 'Confirmed with your school email');
    expect(const EducationLine(kind: EducationKind.student, school: 'UNILAG').textFor(confirmed: true), 'Confirmed student · UNILAG');
  });
}
