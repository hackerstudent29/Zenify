import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../design/zen/zen_components.dart';
import '../../../design/zen/zen_haptics.dart';
import '../../../design/zen/zen_icons.dart';
import '../../../design/zen/zen_inputs.dart';
import '../../../design/zen/zen_sheet.dart';
import '../../../design/zen/zen_tokens.dart';
import '../../replay/presentation/v2/replay_controller.dart';
import '../domain/countries.dart';
import '../domain/user_profile.dart';

Future<void> showEditProfileSheet(BuildContext context, ReplayController c) =>
    showZenSheet<void>(context, heightFraction: 0.94, builder: (_) => _Editor(c: c));

class _Editor extends StatefulWidget {
  const _Editor({required this.c});
  final ReplayController c;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final UserProfile _p = widget.c.initialProfileDraft == null
      ? UserProfile(username: '')
      : UserProfile.fromJson(widget.c.initialProfileDraft!.toJson());
  late final TextEditingController _user = TextEditingController(text: _p.username);
  late final TextEditingController _name = TextEditingController(text: _p.realName);
  late final TextEditingController _age = TextEditingController(text: _p.age?.toString() ?? '');
  late final TextEditingController _bio = TextEditingController(text: _p.bio);
  final TextEditingController _custom = TextEditingController();
  String? _userErr;
  String? _ageErr;
  ZenButtonPhase _phase = ZenButtonPhase.idle;

  @override
  void dispose() {
    for (final c in [_user, _name, _age, _bio, _custom]) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(List<String> list, String v) {
    ZenHaptics.tick();
    setState(() {
      final i = list.indexWhere((e) => e.toLowerCase() == v.toLowerCase());
      if (i >= 0) {
        list.removeAt(i);
      } else if (list.length < ProfileRules.prefMax) {
        list.add(v);
      }
    });
  }

  Future<void> _save() async {
    _p
      ..username = _user.text
      ..realName = _name.text
      ..bio = _bio.text
      ..age = int.tryParse(_age.text.trim());
    _p.sanitize();
    final ue = ProfileRules.validateUsername(_p.username);
    final ae = _age.text.trim().isNotEmpty ? ProfileRules.validateAge(int.tryParse(_age.text.trim())) : null;
    if (ue != null || ae != null) {
      ZenHaptics.error();
      setState(() {
        _userErr = ue;
        _ageErr = ae;
      });
      return;
    }
    setState(() => _phase = ZenButtonPhase.loading);
    try {
      await widget.c.saveProfile(_p);
      if (!mounted) return;
      setState(() => _phase = ZenButtonPhase.done);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (mounted) ZenSheet.close(context);
    } catch (_) {
      if (!mounted) return;
      ZenHaptics.error();
      setState(() => _phase = ZenButtonPhase.idle);
      ZenToast.show(context, 'Could not save', icon: ZenIcon.close, color: ZenColors.accent);
    }
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 24, 0, 10), child: Text(t.toUpperCase(), style: ZenType.eyebrow));

  @override
  Widget build(BuildContext context) {
    final country = countryByCode(_p.country);
    final pr = _p.privacy;
    void priv(ProfilePrivacy v) => setState(() => _p.privacy = v);
    return Column(children: [
      const ZenSheetHeader(title: 'Edit profile'),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 12), children: [
          ZenTextField(label: 'Username', controller: _user, maxLength: 20, prefix: const Text('@', style: ZenType.headline), error: _userErr, onChanged: (_) => setState(() => _userErr = null), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_.]'))]),
          const SizedBox(height: 12),
          ZenTextField(label: 'Real name', controller: _name, maxLength: ProfileRules.nameMax),
          const SizedBox(height: 12),
          ZenTextField(label: 'Age', controller: _age, maxLength: 3, keyboardType: TextInputType.number, error: _ageErr, inputFormatters: [FilteringTextInputFormatter.digitsOnly], onChanged: (_) => setState(() => _ageErr = null)),
          _label('Gender'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final g in Gender.values)
              ZenChoiceChip(label: g.label, selected: _p.gender == g, onTap: () {
                ZenHaptics.tick();
                setState(() => _p.gender = _p.gender == g ? null : g);
              }),
          ]),
          _label('Country'),
          ZenPressable(
            onTap: () async {
              final picked = await showZenSheet<String>(context, heightFraction: 0.8, builder: (_) => const _CountryPicker());
              if (picked != null) setState(() => _p.country = picked);
            },
            child: ZenCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              radius: ZenRadius.m,
              child: Row(children: [
                Text(country?.flag ?? '🌐', style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 12),
                Expanded(child: Text(country?.name ?? 'Choose country', style: ZenType.headline.copyWith(color: country == null ? ZenColors.textFaint : ZenColors.text))),
                const ZenIconView(ZenIcon.chevronRight, size: 16, color: ZenColors.textFaint),
              ]),
            ),
          ),
          _label('Languages'),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final l in {...kLanguagePresets, ..._p.languages}) ZenChoiceChip(label: l, selected: _p.languages.any((e) => e.toLowerCase() == l.toLowerCase()), onTap: () => _toggle(_p.languages, l))]),
          _label('Genres'),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final g in {...kGenrePresets, ..._p.genres}) ZenChoiceChip(label: g, selected: _p.genres.any((e) => e.toLowerCase() == g.toLowerCase()), onTap: () => _toggle(_p.genres, g))]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: ZenTextField(label: 'Add your own', controller: _custom, maxLength: ProfileRules.prefLenMax)),
            const SizedBox(width: 10),
            ZenButton(icon: ZenIcon.plus, style: ZenButtonStyle.glass, onPressed: () {
              final v = ProfileRules.clean(_custom.text, ProfileRules.prefLenMax);
              if (v.isEmpty) return;
              setState(() {
                if (!_p.genres.any((e) => e.toLowerCase() == v.toLowerCase()) && _p.genres.length < ProfileRules.prefMax) _p.genres.add(v);
                _custom.clear();
              });
            }),
          ]),
          _label('About you'),
          ZenTextField(label: 'Bio', controller: _bio, maxLength: ProfileRules.bioMax, maxLines: 4, hint: 'Say something about your music'),
          _label('Who can see what'),
          ZenCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(children: [
              _Priv('Real name', pr.showRealName, (v) => priv(pr.copyWith(showRealName: v))),
              _Priv('Age', pr.showAge, (v) => priv(pr.copyWith(showAge: v))),
              _Priv('Gender', pr.showGender, (v) => priv(pr.copyWith(showGender: v))),
              _Priv('Country', pr.showCountry, (v) => priv(pr.copyWith(showCountry: v))),
              _Priv('Languages & genres', pr.showPreferences, (v) => priv(pr.copyWith(showPreferences: v))),
              _Priv('Listening stats', pr.showStats, (v) => priv(pr.copyWith(showStats: v))),
              _Priv('Top artists', pr.showTopArtists, (v) => priv(pr.copyWith(showTopArtists: v))),
              _Priv('Badges & titles', pr.showBadges, (v) => priv(pr.copyWith(showBadges: v)), last: true),
            ]),
          ),
          const SizedBox(height: 10),
          Text('Your email, listening history and exact times are never shown.', textAlign: TextAlign.center, style: ZenType.caption),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 14),
        child: ZenButton(label: 'Save', style: ZenButtonStyle.gold, expand: true, phase: _phase, onPressed: _save),
      ),
    ]);
  }
}

class _Priv extends StatelessWidget {
  const _Priv(this.label, this.on, this.onChanged, {this.last = false});
  final String label;
  final bool on;
  final ValueChanged<bool> onChanged;
  final bool last;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: ZenColors.stroke, width: 0.6))),
        child: Row(children: [
          ZenIconView(on ? ZenIcon.eye : ZenIcon.eyeOff, size: 18, color: on ? ZenColors.gold : ZenColors.textFaint),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: ZenType.headline.copyWith(fontSize: 15))),
          ZenSwitch(value: on, onChanged: onChanged),
        ]),
      );
}

class _CountryPicker extends StatefulWidget {
  const _CountryPicker();
  @override
  State<_CountryPicker> createState() => _CountryPickerState();
}

class _CountryPickerState extends State<_CountryPicker> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final list = [for (final c in kCountries) if (c.name.toLowerCase().contains(_q.toLowerCase())) c];
    return Column(children: [
      const ZenSheetHeader(title: 'Country'),
      Padding(padding: const EdgeInsets.fromLTRB(22, 0, 22, 10), child: ZenTextField(label: 'Search', onChanged: (v) => setState(() => _q = v), prefix: const ZenIconView(ZenIcon.search, size: 18, color: ZenColors.textFaint))),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
          itemCount: list.length,
          itemBuilder: (_, i) => ZenPressable(
            onTap: () => ZenSheet.close(context, list[i].code),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12), child: Row(children: [Text(list[i].flag, style: const TextStyle(fontSize: 24)), const SizedBox(width: 14), Expanded(child: Text(list[i].name, style: ZenType.headline.copyWith(fontSize: 16)))])),
          ),
        ),
      ),
    ]);
  }
}
