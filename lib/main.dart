import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'api.dart';

const teal = Color(0xFF106C66);
const ink = Color(0xFF182F40);
const muted = Color(0xFF5E7080);
const line = Color(0xFFE1E7ED);
const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const semesters = ['1st Semester', '2nd Semester', 'Summer'];
SemanticsHandle? semanticsHandle;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  semanticsHandle = SemanticsBinding.instance.ensureSemantics();
  runApp(const T4CApp());
}

class T4CApp extends StatelessWidget {
  const T4CApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'T4C System · Time for Class System',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: teal, primary: teal, surface: Colors.white),
      scaffoldBackgroundColor: const Color(0xFFF5F7FA),
      textTheme: ThemeData.light().textTheme.apply(bodyColor: ink, displayColor: ink),
      dividerColor: line,
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 17),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)))),
    ),
    home: const Workspace(),
  );
}

Widget panel(Widget child, {EdgeInsets padding = const EdgeInsets.all(24)}) => Container(
  padding: padding, decoration: BoxDecoration(color: Colors.white, border: Border.all(color: line), borderRadius: BorderRadius.circular(16)), child: child,
);
Widget title(String text, {double size = 22}) => Text(text, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, letterSpacing: -.4));
Widget note(String text) => Text(text, style: const TextStyle(color: muted, height: 1.5));
Widget gap([double height = 16]) => SizedBox(height: height);
Widget tag(String text, {Color color = teal}) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: color.withAlpha(20), borderRadius: BorderRadius.circular(7)), child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)));
Widget notice(String message, {bool error = false}) => Semantics(liveRegion: true, child: Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: error ? const Color(0xFFFFF0EF) : const Color(0xFFEAF5F0), borderRadius: BorderRadius.circular(10)), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(error ? Icons.error_outline : Icons.check_circle_outline, color: error ? Colors.red.shade800 : teal), const SizedBox(width: 12), Expanded(child: Text(message, style: TextStyle(color: error ? Colors.red.shade900 : teal, height: 1.5)))])));

class Workspace extends StatefulWidget {
  const Workspace({super.key});
  @override
  State<Workspace> createState() => WorkspaceState();
}

class WorkspaceState extends State<Workspace> {
  final api = Api();
  JsonMap? user;
  JsonMap data = {};
  bool loading = true;
  String? error;
  String page = 'Dashboard';
  String semester = '1st Semester';
  String year = '2026-2027';
  static const destinations = <String, IconData>{'Dashboard': Icons.space_dashboard_outlined, 'Schedules': Icons.calendar_month_outlined, 'Rooms': Icons.meeting_room_outlined, 'Subjects': Icons.auto_stories_outlined, 'Instructors': Icons.people_outline, 'Sections': Icons.groups_outlined, 'Reports': Icons.bar_chart_outlined, 'Account': Icons.manage_accounts_outlined};
  bool get admin => user?['role'] == 'admin';
  bool get canSchedule => user?['role'] != 'viewer';
  List<JsonMap> records(String table) => (data[table] as List? ?? []).map((r) => Map<String, dynamic>.from(r as Map)).toList();
  List<JsonMap> get termSchedules => records('schedules').where((r) => r['semester'] == semester && r['school_year'] == year).toList();
  String name(String table, dynamic id, [String key = 'name']) => records(table).where((r) => r['id'] == id).firstOrNull?[key]?.toString() ?? 'Unknown';

  @override
  void initState() { super.initState(); restore(); }
  @override
  void dispose() { api.client.close(); super.dispose(); }

  Future<void> restore() async {
    setState(() { loading = true; error = null; });
    try {
      final result = await api.request('GET', 'session');
      user = result['user'] as JsonMap;
      data = await api.request('GET', 'state');
    } on ApiFailure catch (e) {
      if (e.status == 401) { user = null; } else { error = e.message; }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> reload() async {
    try {
      final result = await api.request('GET', 'state');
      if (mounted) setState(() { data = result; error = null; });
    } on ApiFailure catch (e) {
      if (e.status == 401 && mounted) { setState(() { user = null; data = {}; }); }
      rethrow;
    }
  }

  void toast(String message) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message))); }
  void go(String next) { setState(() => page = next); }

  Future<void> logout() async {
    try { await api.request('POST','logout'); if (mounted) setState(() { user = null; data = {}; page = 'Dashboard'; }); }
    catch (e) { toast(e.toString()); }
  }

  Future<bool> confirm(String message) async => await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Delete record?'), content: Text(message), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep record')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete'))])) ?? false;

  Future<void> remove(String table, JsonMap row) async {
    if (!await confirm('Delete ${row['name'] ?? 'schedule #${row['id']}'}? This cannot be undone. Assigned resources cannot be deleted.')) return;
    try { await api.request('DELETE','$table/${row['id']}'); await reload(); toast('Record deleted.'); }
    catch (e) { toast(e.toString()); }
  }

  Future<void> editResource(String table, [JsonMap? row]) async {
    await showDialog<void>(context: context, builder: (context) => Dialog(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 540, maxHeight: 760), child: SingleChildScrollView(padding: const EdgeInsets.all(26), child: ResourceEditor(table: table, row: row, api: api, onSaved: () async { await reload(); if (context.mounted) Navigator.pop(context); }, onCancel: () => Navigator.pop(context))))));
  }

  Widget navigation({bool drawer = false}) => Container(width: 238, color: const Color(0xFF102E34), child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Padding(padding: const EdgeInsets.fromLTRB(24, 32, 20, 28), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: const Color(0xFFBAE5C9), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.schedule, color: Color(0xFF102E34))), const SizedBox(width: 12), const Text('T4C System', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700))]), gap(12), const Text('TIME FOR CLASS SYSTEM', style: TextStyle(color: Color(0xFFA9C4C4), fontSize: 10, letterSpacing: 1.7))])),
    const Padding(padding: EdgeInsets.only(left: 24, bottom: 12), child: Text('WORKSPACE', style: TextStyle(color: Color(0xFF97B7B9), fontSize: 11, letterSpacing: 1.5))),
    Expanded(child: ListView(children: [for (final e in destinations.entries) Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3), child: ListTile(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), selected: page == e.key, selectedTileColor: const Color(0xFF244B4E), leading: Icon(e.value, color: page == e.key ? const Color(0xFFBDE8CC) : const Color(0xFFAEC2C5)), title: Text(e.key, style: TextStyle(color: page == e.key ? Colors.white : const Color(0xFFD0DDDF), fontSize: 14)), onTap: () { go(e.key); if (drawer) Navigator.pop(context); }))])),
    Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Divider(color: Color(0xFF315054)), gap(12), Text(user?['username'] ?? '', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)), gap(4), Text('${user?['role']} workspace', style: const TextStyle(color: Color(0xFFAEC2C5), fontSize: 12)), gap(12), TextButton.icon(onPressed: logout, icon: const Icon(Icons.logout, color: Color(0xFFAEC2C5), size: 18), label: const Text('Sign out', style: TextStyle(color: Colors.white)))])),
  ])));

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (error != null) return Scaffold(body: Center(child: SizedBox(width: 450, child: panel(Column(mainAxisSize: MainAxisSize.min, children: [notice(error!, error: true), gap(), FilledButton(onPressed: restore, child: const Text('Retry connection'))])))));
    if (user == null) return Login(api: api, onLogin: (result) async { user = result['user'] as JsonMap; await restore(); });
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 1000;
      return Scaffold(
        drawer: wide ? null : Drawer(width: 238, child: navigation(drawer: true)),
        body: Row(children: [if (wide) navigation(), Expanded(child: SafeArea(child: Column(children: [
          Container(color: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14), child: Row(children: [if (!wide) Builder(builder: (context) => IconButton(tooltip: 'Open navigation', onPressed: () => Scaffold.of(context).openDrawer(), icon: const Icon(Icons.menu))), Expanded(child: Text('Academic operations / $page', style: const TextStyle(color: muted, fontSize: 12))), IconButton(tooltip: 'Refresh records', onPressed: () async { try { await reload(); toast('Records refreshed.'); } catch (e) { toast(e.toString()); } }, icon: const Icon(Icons.refresh, size: 21)), const SizedBox(width: 12), CircleAvatar(radius: 18, backgroundColor: const Color(0xFFE2F1EA), child: Text((user!['username'] as String).substring(0,1).toUpperCase(), style: const TextStyle(color: teal)))])),
          Expanded(child: SingleChildScrollView(padding: EdgeInsets.all(wide ? 32 : 16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 24, runSpacing: 16, alignment: WrapAlignment.spaceBetween, children: [SizedBox(width: wide ? 380 : 280, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title(page == 'Dashboard' ? 'Welcome, ${user!['username']}' : page == 'Account' ? 'Account & access' : page, size: 30), gap(6), note(subtitle)])),
              SizedBox(width: 180, child: DropdownButtonFormField<String>(value: semester, decoration: const InputDecoration(labelText: 'Academic term'), items: semesters.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (value) => setState(() => semester = value!))),
              SizedBox(width: 150, child: DropdownButtonFormField<String>(value: year, decoration: const InputDecoration(labelText: 'School year'), items: ({for (int y = 2024; y <= DateTime.now().year + 5; y++) '$y-${y + 1}', ...records('schedules').map((r) => r['school_year'] as String)}.toList()..sort()).map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (value) => setState(() => year = value!))),
            ]), gap(28),
            if (page == 'Dashboard') dashboard(),
            if (page == 'Schedules') SchedulePage(key: ValueKey('schedule-$year-$semester'), owner: this),
            if (['Rooms','Subjects','Instructors','Sections'].contains(page)) ResourcePage(key: ValueKey('$page-$year-$semester'), table: page.toLowerCase(), owner: this),
            if (page == 'Reports') ReportPage(key: ValueKey('reports-$year-$semester'), owner: this),
            if (page == 'Account') AccountPage(api: api, admin: admin, onPasswordChanged: () { setState(() { user = null; data = {}; }); }),
            gap(32), note('T4C System  /  Time for Class System'),
          ]))),
        ])))]),
      );
    });
  }

  String get subtitle => switch(page) {
    'Dashboard' => 'A clearer view of your academic day.',
    'Schedules' => 'Build the schedule. Block the conflict.',
    'Rooms' => 'Manage campus spaces, capacity, and availability.',
    'Subjects' => 'Keep your curriculum organized and ready to assign.',
    'Instructors' => 'Manage faculty availability and teaching assignments.',
    'Sections' => 'Organize class groups and student counts.',
    'Reports' => 'Turn your schedules into clear, printable insights.',
    _ => 'Manage your password and authorized access.',
  };

  Widget stat(String label, String value, IconData icon, String detail) => SizedBox(width: 225, child: panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(icon, color: teal, size: 21), const Spacer(), const Icon(Icons.north_east, size: 15, color: muted)]), gap(20), title(value, size: 32), gap(4), Text(label, style: const TextStyle(fontWeight: FontWeight.w600)), gap(8), note(detail)])));

  Widget dashboard() {
    final alerts = records('conflicts');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 16, runSpacing: 16, children: [stat('Total instructors','${records('instructors').length}',Icons.people_outline,'Faculty in your directory'),stat('Total rooms','${records('rooms').length}',Icons.meeting_room_outlined,'Campus learning spaces'),stat('Total subjects','${records('subjects').length}',Icons.auto_stories_outlined,'Subjects ready to schedule'),stat('Active schedules','${termSchedules.length}',Icons.calendar_month_outlined,'In the selected term')]), gap(24),
      LayoutBuilder(builder: (context, constraints) {
        final conflictsPanel = panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Expanded(child: title('Conflict alerts')), tag('${alerts.length} issues',color: alerts.isEmpty ? teal : Colors.red.shade800)]),gap(8),note('All saved schedules are checked against current resources.'),gap(24), if (alerts.isEmpty) notice('All clear. No resource conflicts detected. New entries are checked before saving.') else ...alerts.take(4).map((a) => Padding(padding: const EdgeInsets.only(bottom: 8), child: notice('Schedule #${a['id']}: ${(a['issues'] as List).join('; ')}',error: true))),gap(16), TextButton.icon(onPressed: () => showDialog<void>(context: context,builder: (context) => AlertDialog(title: const Text('All conflict checks'),content: SizedBox(width: 520, child: SingleChildScrollView(child: Text(alerts.isEmpty ? 'No saved conflicts. Checks cover duplicates, instructor, room and section overlaps, capacity, maintenance, and availability.' : alerts.map((a) => 'Schedule #${a['id']}\n${(a['issues'] as List).join('\n')}').join('\n\n')))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))])),icon: const Icon(Icons.fact_check_outlined),label: const Text('View all conflicts'))]));
        final actions = panel(Column(crossAxisAlignment: CrossAxisAlignment.start,children:[title('Quick actions'),gap(8),note('Your most-used tasks, one click away.'),gap(24),Wrap(spacing:12,runSpacing:12,children:[if(canSchedule) action('Create schedule',Icons.add_chart,()=>go('Schedules')),if(admin)...[action('Add room',Icons.add_business,()=>editResource('rooms')),action('Add subject',Icons.library_add_outlined,()=>editResource('subjects')),action('Add instructor',Icons.person_add_alt,()=>editResource('instructors'))],action('View reports',Icons.description_outlined,()=>go('Reports'))])]));
        return constraints.maxWidth > 800 ? Row(crossAxisAlignment: CrossAxisAlignment.start,children:[Expanded(child:conflictsPanel),const SizedBox(width:24),Expanded(child:actions)]) : Column(children:[conflictsPanel,gap(),actions]);
      }),gap(24),panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:title('Schedule overview')),TextButton(onPressed:()=>go('Schedules'),child:const Text('View schedules →'))]),gap(8),note('$semester · $year'),gap(16),ScheduleTable(owner:this,schedules:termSchedules.take(5).toList())])),
    ]);
  }
  Widget action(String text,IconData icon,VoidCallback callback)=>SizedBox(width:185,child:OutlinedButton.icon(onPressed:callback,icon:Icon(icon,size:19),label:Text(text)));
}

class Login extends StatefulWidget {
  final Api api;
  final Future<void> Function(JsonMap) onLogin;
  const Login({super.key,required this.api,required this.onLogin});
  @override
  State<Login> createState()=>_LoginState();
}
class _LoginState extends State<Login>{
  final form=GlobalKey<FormState>();
  final username=TextEditingController(),password=TextEditingController();
  bool busy=false, hidden=true;
  String? error;
  @override
  void dispose(){username.dispose();password.dispose();super.dispose();}
  Future<void> submit() async{
    if(busy||!form.currentState!.validate())return;
    setState((){busy=true;error=null;});
    try{final result=await widget.api.request('POST','login',{'username':username.text.trim(),'password':password.text});await widget.onLogin(result);}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:450),child:panel(Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Icon(Icons.schedule,color:teal,size:44),gap(20),title('T4C System',size:32),gap(6),note('Time for Class System'),gap(32),title('Welcome back'),gap(8),note('Sign in to your academic workspace.'),gap(24),if(error!=null)...[notice(error!,error:true),gap()],TextFormField(controller:username,autofocus:true,autofillHints:const[AutofillHints.username],decoration:const InputDecoration(labelText:'Username'),validator:(v)=>v==null||v.trim().isEmpty?'Enter your username.':null),gap(),TextFormField(controller:password,obscureText:hidden,autofillHints:const[AutofillHints.password],onFieldSubmitted:(_)=>submit(),decoration:InputDecoration(labelText:'Password',suffixIcon:IconButton(tooltip:hidden?'Show password':'Hide password',onPressed:()=>setState(()=>hidden=!hidden),icon:Icon(hidden?Icons.visibility_outlined:Icons.visibility_off_outlined))),validator:(v)=>v==null||v.isEmpty?'Enter your password.':null),gap(24),SizedBox(width:double.infinity,child:FilledButton(onPressed:busy?null:submit,child:Text(busy?'Signing in…':'Sign in'))),gap(20),note('Need access? Contact your system administrator.')])))))));
}

class ScheduleTable extends StatelessWidget{
  final WorkspaceState owner;
  final List<JsonMap> schedules;
  final void Function(JsonMap)? onEdit;
  const ScheduleTable({super.key,required this.owner,required this.schedules,this.onEdit});
  @override
  Widget build(BuildContext context){
    if(schedules.isEmpty)return Padding(padding:const EdgeInsets.all(24),child:note('No schedules found. Adjust your filters or create the first class.'));
    return SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(headingRowColor:const WidgetStatePropertyAll(Color(0xFFF5F8FA)),columnSpacing:24,dataRowMinHeight:64,dataRowMaxHeight:88,columns:[for(final c in ['SUBJECT','INSTRUCTOR','ROOM','SECTION','DAYS','TIME',if(onEdit!=null)'ACTIONS'])DataColumn(label:Text(c,style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:muted)))],rows:schedules.map((r)=>DataRow(cells:[DataCell(SizedBox(width:180,child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(owner.name('subjects',r['subject_id']),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),Text(owner.name('subjects',r['subject_id'],'code'),style:const TextStyle(fontSize:12,color:muted))]))),DataCell(Text(owner.name('instructors',r['instructor_id']))),DataCell(tag(owner.name('rooms',r['room_id']))),DataCell(Text(owner.name('sections',r['section_id']))),DataCell(Text((r['days'] as String).replaceAll(',', ', '))),DataCell(Text('${r['start']}–${r['end']}')),if(onEdit!=null)DataCell(Row(children:[IconButton(tooltip:'Edit schedule',onPressed:()=>onEdit!(r),icon:const Icon(Icons.edit_outlined,size:19)),IconButton(tooltip:'Delete schedule',onPressed:()=>owner.remove('schedules',r),icon:const Icon(Icons.delete_outline,size:19))]))])).toList()));
  }
}

class SchedulePage extends StatefulWidget{
  final WorkspaceState owner;
  const SchedulePage({super.key,required this.owner});
  @override
  State<SchedulePage> createState()=>_SchedulePageState();
}
class _SchedulePageState extends State<SchedulePage>{
  final form=GlobalKey<FormState>();
  final start=TextEditingController(text:'08:00'),end=TextEditingController(text:'09:00');
  int? id,subject,instructor,room,section;
  Set<String> selectedDays={'Mon','Wed','Fri'};
  bool busy=false;
  String? message;
  bool problem=false;
  String query='';
  int offset=0;
  String filterRoom='',filterInstructor='',filterSection='';
  WorkspaceState get owner=>widget.owner;
  @override
  void dispose(){start.dispose();end.dispose();super.dispose();}
  JsonMap payload()=>{'subject_id':subject,'instructor_id':instructor,'room_id':room,'section_id':section,'days':selectedDays.toList(),'start':start.text.trim(),'end':end.text.trim(),'semester':owner.semester,'school_year':owner.year,if(id!=null)'id':id};
  void reset(){setState((){id=null;subject=null;instructor=null;room=null;section=null;selectedDays={'Mon','Wed','Fri'};start.text='08:00';end.text='09:00';message=null;});form.currentState?.reset();}
  void edit(JsonMap r){setState((){id=r['id'] as int;subject=r['subject_id'] as int;instructor=r['instructor_id'] as int;room=r['room_id'] as int;section=r['section_id'] as int;selectedDays=(r['days'] as String).split(',').toSet();start.text=r['start'] as String;end.text=r['end'] as String;message='Editing schedule #$id. Save to recheck all conflicts.';problem=false;});}
  Future<void> submit({bool validateOnly=false})async{
    if(busy||!form.currentState!.validate())return;
    if(selectedDays.isEmpty){setState((){message='Choose at least one class day.';problem=true;});return;}
    setState((){busy=true;message=null;});
    try{
      if(validateOnly){final result=await owner.api.request('POST','schedules/validate',payload());if(mounted)setState((){problem=result['valid']!=true;message=problem?(result['conflicts'] as List).join('\n'):'No conflicts found. You can save this schedule.';});}
      else{await owner.api.request(id==null?'POST':'PUT',id==null?'schedules':'schedules/$id',payload());await owner.reload();if(mounted){reset();setState((){message='Schedule saved. All resource checks passed.';problem=false;});}}
    }catch(e){if(mounted)setState((){message=e.toString();problem=true;});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget choose(String label,String table,int? value,void Function(int?) change)=>Padding(padding:const EdgeInsets.only(bottom:16),child:DropdownButtonFormField<int>(key:ValueKey('$label-$id-$value'),value:owner.records(table).any((r)=>r['id']==value)?value:null,isExpanded:true,decoration:InputDecoration(labelText:label),items:owner.records(table).map((r)=>DropdownMenuItem<int>(value:r['id'] as int,child:Text('${r['name']}',overflow:TextOverflow.ellipsis))).toList(),onChanged:busy?null:(v)=>setState((){change(v);message=null;}),validator:(v)=>v==null?'Choose ${label.toLowerCase()}.':null));
  Widget editor()=>panel(Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title(id==null?'Create class schedule':'Edit class schedule',size:20),gap(8),note('Assign resources, validate, then save.'),gap(24),choose('Subject','subjects',subject,(v)=>subject=v),choose('Instructor','instructors',instructor,(v)=>instructor=v),choose('Room','rooms',room,(v)=>room=v),choose('Section','sections',section,(v)=>section=v),const Text('Class days',style:TextStyle(fontWeight:FontWeight.w600)),gap(8),Wrap(spacing:6,runSpacing:6,children:days.map((d)=>FilterChip(label:Text(d),selected:selectedDays.contains(d),onSelected:busy?null:(checked)=>setState((){checked?selectedDays.add(d):selectedDays.remove(d);message=null;}))).toList()),gap(16),Row(children:[Expanded(child:TextFormField(controller:start,decoration:const InputDecoration(labelText:'Start · 24h',hintText:'08:00'),validator:timeValidator,onChanged:(_)=>setState(()=>message=null))),const SizedBox(width:12),Expanded(child:TextFormField(controller:end,decoration:const InputDecoration(labelText:'End · 24h',hintText:'09:00'),validator:timeValidator,onChanged:(_)=>setState(()=>message=null)))]),gap(16),note('${owner.semester}\nSchool year ${owner.year}'),gap(24),SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:busy?null:()=>submit(validateOnly:true),icon:const Icon(Icons.fact_check_outlined,size:18),label:const Text('Validate schedule'))),gap(10),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:busy?null:()=>submit(),icon:const Icon(Icons.check,size:18),label:Text(busy?'Checking…':id==null?'Save schedule':'Save changes'))),Center(child:TextButton(onPressed:busy?null:reset,child:Text(id==null?'Clear form':'Cancel editing')))])));
  @override
  Widget build(BuildContext context){
    final filtered=owner.termSchedules.where((r){final text=['subjects','instructors','rooms','sections'].map((t)=>owner.name(t,r[{'subjects':'subject_id','instructors':'instructor_id','rooms':'room_id','sections':'section_id'}[t]])).join(' ').toLowerCase();return text.contains(query.toLowerCase())&&(filterRoom.isEmpty||r['room_id'].toString()==filterRoom)&&(filterInstructor.isEmpty||r['instructor_id'].toString()==filterInstructor)&&(filterSection.isEmpty||r['section_id'].toString()==filterSection);}).toList();
    final safeOffset=offset<filtered.length?offset:0;
    final list=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(message!=null)...[notice(message!,error:problem),gap()],panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title('Existing schedules',size:20),gap(8),note('${filtered.length} classes · ${owner.semester} · ${owner.year}'),gap(20),TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Search subject, instructor, room, or section'),onChanged:(v)=>setState((){query=v;offset=0;})),gap(12),Wrap(spacing:12,runSpacing:12,children:[filter('Room','rooms',filterRoom,(v)=>filterRoom=v),filter('Instructor','instructors',filterInstructor,(v)=>filterInstructor=v),filter('Section','sections',filterSection,(v)=>filterSection=v)]),gap(20),ScheduleTable(owner:owner,schedules:filtered.skip(safeOffset).take(8).toList(),onEdit:owner.canSchedule?edit:null),gap(16),Row(children:[Expanded(child:note(filtered.isEmpty?'0 schedules':'Showing ${safeOffset+1}–${(safeOffset+8).clamp(0,filtered.length)} of ${filtered.length}')),IconButton(tooltip:'Previous page',onPressed:safeOffset>0?()=>setState(()=>offset=safeOffset-8):null,icon:const Icon(Icons.chevron_left)),IconButton(tooltip:'Next page',onPressed:safeOffset+8<filtered.length?()=>setState(()=>offset=safeOffset+8):null,icon:const Icon(Icons.chevron_right))])])),gap(16),note('Saving always repeats validation. Instructor, room, and section overlaps are blocked before the record is committed.')]);
    return LayoutBuilder(builder:(context,c){if(!owner.canSchedule)return list;return c.maxWidth>=900?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:310,child:editor()),const SizedBox(width:24),Expanded(child:list)]):Column(children:[editor(),gap(24),list]);});
  }
  Widget filter(String label,String table,String value,void Function(String) change)=>SizedBox(width:180,child:DropdownButtonFormField<String>(value:value,isExpanded:true,decoration:InputDecoration(labelText:label),items:[DropdownMenuItem(value:'',child:Text('All ${table}')),if(value.isNotEmpty&&!owner.records(table).any((r)=>r['id'].toString()==value))DropdownMenuItem(value:value,child:const Text('Removed resource')),...owner.records(table).map((r)=>DropdownMenuItem(value:r['id'].toString(),child:Text('${r['name']}',overflow:TextOverflow.ellipsis)))],onChanged:(v)=>setState((){change(v!);offset=0;})));
}
String? timeValidator(String? value)=>value!=null&&RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value.trim())?null:'Use HH:MM (24h).';

class ResourcePage extends StatefulWidget{
  final String table;
  final WorkspaceState owner;
  const ResourcePage({super.key,required this.table,required this.owner});
  @override
  State<ResourcePage> createState()=>_ResourcePageState();
}
class _ResourcePageState extends State<ResourcePage>{
  String query='',category='',units='';
  int offset=0;
  JsonMap? selected;
  int editorVersion=0;
  WorkspaceState get owner=>widget.owner;
  String get table=>widget.table;
  String get singular=>{'rooms':'room','subjects':'subject','instructors':'instructor','sections':'section'}[table]!;
  void edit(JsonMap? row){if(table=='subjects'){setState((){selected=row;editorVersion++;});}else{owner.editResource(table,row);}}
  double weeklyHours(JsonMap r){int mins(String s){final parts=s.split(':');return int.parse(parts[0])*60+int.parse(parts[1]);}return(mins(r['end'] as String)-mins(r['start'] as String))/60*(r['days'] as String).split(',').length;}
  String status(JsonMap r){
    if(r['status']=='Maintenance')return 'Maintenance';
    // Device-local clock; the academic timezone must match campus time.
    final now=DateTime.now(),today=days[DateTime.now().weekday-1];
    final time='${now.hour.toString().padLeft(2,'0')}:${now.minute.toString().padLeft(2,'0')}';
    return owner.termSchedules.any((s)=>s['room_id']==r['id']&&(s['days'] as String).split(',').contains(today)&&(s['start'] as String).compareTo(time)<=0&&(s['end'] as String).compareTo(time)>0)?'In Use':'Available';
  }
  int load(JsonMap r){final unique=<String,int>{};for(final s in owner.termSchedules.where((s)=>s['instructor_id']==r['id'])){unique['${s['subject_id']}-${s['section_id']}']=int.tryParse(owner.name('subjects',s['subject_id'],'units'))??0;}return unique.values.fold(0,(a,b)=>a+b);}
  @override
  Widget build(BuildContext context){
    final all=owner.records(table);
    final filtered=all.where((r)=>r.values.join(' ').toLowerCase().contains(query.toLowerCase())&&(category.isEmpty||(table=='rooms'?status(r):r['department'])==category)&&(units.isEmpty||r['units'].toString()==units)).toList();
    final safeOffset=offset<filtered.length?offset:0;
    final cols=switch(table){'rooms'=>['ROOM NAME','CAPACITY','STATUS','LOCATION'],'subjects'=>['CODE','SUBJECT NAME','UNITS','DEPARTMENT'],'instructors'=>['INSTRUCTOR','DEPARTMENT','AVAILABILITY','TEACHING LOAD'],_=>['SECTION NAME','GRADE / LEVEL','STUDENTS']};
    final list=panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Wrap(spacing:16,runSpacing:12,children:[SizedBox(width:300,child:TextField(decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:'Search $table'),onChanged:(v)=>setState((){query=v;offset=0;}))),
        if(table!='sections')SizedBox(width:200,child:DropdownButtonFormField<String>(value:category,decoration:InputDecoration(labelText:table=='rooms'?'Status':'Department'),isExpanded:true,items:[const DropdownMenuItem(value:'',child:Text('All')),if(category.isNotEmpty&&table!='rooms'&&!all.any((r)=>r['department']==category))DropdownMenuItem(value:category,child:Text(category)),...(table=='rooms'?['Available','In Use','Maintenance']:all.map((r)=>r['department'] as String).toSet().toList()).map((c)=>DropdownMenuItem(value:c,child:Text(c,overflow:TextOverflow.ellipsis)))],onChanged:(v)=>setState((){category=v!;offset=0;}))),
        if(table=='subjects')SizedBox(width:130,child:DropdownButtonFormField<String>(value:units,decoration:const InputDecoration(labelText:'Units'),items:[const DropdownMenuItem(value:'',child:Text('All units')),if(units.isNotEmpty&&!all.any((r)=>r['units'].toString()==units))DropdownMenuItem(value:units,child:Text(units)),...(all.map((r)=>r['units'].toString()).toSet().toList()..sort()).map((u)=>DropdownMenuItem(value:u,child:Text(u)))],onChanged:(v)=>setState((){units=v!;offset=0;}))),
      ]),gap(20),
      if(filtered.isEmpty)Padding(padding:const EdgeInsets.all(24),child:note('No $table match these filters.'))else SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(headingRowColor:const WidgetStatePropertyAll(Color(0xFFF5F8FA)),columnSpacing:28,dataRowMinHeight:70,dataRowMaxHeight:90,columns:[for(final c in [...cols,if(owner.admin)'ACTIONS'])DataColumn(label:Text(c,style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:muted)))],rows:filtered.skip(safeOffset).take(8).map((r){final cells=<Widget>[];
        if(table=='rooms'){cells.addAll([Text(r['name'] as String,style:const TextStyle(fontWeight:FontWeight.w600)),Text('${r['capacity']} seats'),tag(status(r),color:status(r)=='Maintenance'?Colors.orange.shade900:teal),Text(r['location'] as String)]);}
        if(table=='subjects'){cells.addAll([tag(r['code'] as String),SizedBox(width:200,child:Text(r['name'] as String)),Text('${r['units']}'),Text(r['department'] as String)]);}
        if(table=='instructors'){cells.addAll([Row(children:[CircleAvatar(radius:17,backgroundColor:const Color(0xFFE7F2EF),child:Text((r['name'] as String).split(' ').where((s)=>s.isNotEmpty).take(2).map((s)=>s[0]).join(),style:const TextStyle(fontSize:11,color:teal))),const SizedBox(width:10),Text(r['name'] as String)]),Text(r['department'] as String),Text('${r['days']}\n${r['start']}–${r['end']}'),tag('${load(r)} units')]);}
        if(table=='sections'){cells.addAll([Text(r['name'] as String,style:const TextStyle(fontWeight:FontWeight.w600)),Text(r['grade'] as String),Text('${r['students']}')]);}
        if(owner.admin)cells.add(Row(children:[IconButton(tooltip:'Edit $singular',onPressed:()=>edit(r),icon:const Icon(Icons.edit_outlined,size:19)),IconButton(tooltip:'Delete $singular',onPressed:()=>owner.remove(table,r),icon:const Icon(Icons.delete_outline,size:19))]));
        return DataRow(cells:cells.map((c)=>DataCell(c)).toList());}).toList())),gap(16),Row(children:[Expanded(child:note(filtered.isEmpty?'0 $table':'Showing ${safeOffset+1}–${(safeOffset+8).clamp(0,filtered.length)} of ${filtered.length} $table')),IconButton(tooltip:'Previous page',onPressed:safeOffset>0?()=>setState(()=>offset=safeOffset-8):null,icon:const Icon(Icons.chevron_left)),IconButton(tooltip:'Next page',onPressed:safeOffset+8<filtered.length?()=>setState(()=>offset=safeOffset+8):null,icon:const Icon(Icons.chevron_right))]),
    ]));
    Widget? side;
    if(table=='rooms'){
      final booked=owner.termSchedules.fold<double>(0,(sum,r)=>sum+weeklyHours(r));
      final percent=all.isEmpty?0.0:booked/(all.length*168)*100;
      side=panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title('Room utilization',size:19),gap(24),Center(child:SizedBox(width:130,height:130,child:Stack(alignment:Alignment.center,children:[SizedBox.expand(child:CircularProgressIndicator(value:(percent/100).clamp(0.0,1.0).toDouble(),strokeWidth:10,backgroundColor:const Color(0xFFE8F0EF),color:teal)),Column(mainAxisSize:MainAxisSize.min,children:[title('${percent.toStringAsFixed(1)}%',size:28),note('scheduled')])]))),gap(24),for(final s in ['Available','In Use','Maintenance'])Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(children:[Expanded(child:Text(s)),Text('${all.where((r)=>status(r)==s).length}',style:const TextStyle(fontWeight:FontWeight.w700))])),const Divider(),note('Based on 168 hours per room per week in the selected term. Status uses your device’s local clock.'),gap(16),OutlinedButton(onPressed:()=>owner.api.report('rooms',{'semester':owner.semester,'school_year':owner.year}),child:const Text('View utilization report'))]));
    }
    if(table=='subjects'&&owner.admin)side=panel(ResourceEditor(key:ValueKey('subject-${selected?['id']}-$editorVersion'),table:'subjects',row:selected,api:owner.api,onSaved:()async{await owner.reload();if(mounted)setState((){selected=null;editorVersion++;});},onCancel:()=>setState((){selected=null;editorVersion++;})));
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(owner.admin)...[Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:()=>edit(null),icon:const Icon(Icons.add,size:18),label:Text('Add $singular'))),gap(16)],LayoutBuilder(builder:(context,c){if(side==null)return list;return c.maxWidth>=950?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:list),const SizedBox(width:20),SizedBox(width:300,child:side)]):Column(children:[list,gap(20),side!]);})]);
  }
}

class ResourceEditor extends StatefulWidget{
  final String table;
  final JsonMap? row;
  final Api api;
  final Future<void> Function() onSaved;
  final VoidCallback onCancel;
  const ResourceEditor({super.key,required this.table,this.row,required this.api,required this.onSaved,required this.onCancel});
  @override
  State<ResourceEditor> createState()=>_ResourceEditorState();
}
class _ResourceEditorState extends State<ResourceEditor>{
  final form=GlobalKey<FormState>();
  final controllers=<String,TextEditingController>{};
  Set<String> availability={...days.take(5)};
  String status='Available';
  String? error;
  bool busy=false;
  Map<String,String> get fields=>switch(widget.table){
    'rooms'=>{'name':'Room name','capacity':'Capacity','location':'Location'},
    'subjects'=>{'code':'Subject code','name':'Subject name','units':'Credit units','department':'Department / category','description':'Description (optional)'},
    'instructors'=>{'name':'Instructor name','department':'Department','start':'Available from · HH:MM','end':'Available until · HH:MM'},
    _=>{'name':'Section name','grade':'Grade / year level','students':'Enrolled students'},
  };
  @override
  void initState(){super.initState();for(final key in fields.keys){controllers[key]=TextEditingController(text:widget.row?[key]?.toString()??(key=='start'?'08:00':key=='end'?'17:00':''));}if(widget.row?['days']!=null)availability=(widget.row!['days'] as String).split(',').toSet();status=widget.row?['status'] as String? ??'Available';}
  @override
  void dispose(){for(final c in controllers.values){c.dispose();}super.dispose();}
  Future<void> save()async{
    if(busy||!form.currentState!.validate())return;
    setState((){busy=true;error=null;});
    try{
      final body=<String,dynamic>{for(final e in controllers.entries)e.key:e.value.text.trim(),if(widget.table=='rooms')'status':status,if(widget.table=='instructors')'days':availability.toList()};
      await widget.api.request(widget.row==null?'POST':'PUT',widget.row==null?widget.table:'${widget.table}/${widget.row!['id']}',body);
      await widget.onSaved();
      if(mounted){for(final c in controllers.values){c.clear();}ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Record saved.')));}
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title('${widget.row==null?'Add':'Edit'} ${widget.table=='instructors'?'instructor':widget.table.substring(0,widget.table.length-1)}',size:20),gap(20),if(error!=null)...[notice(error!,error:true),gap()],for(final e in fields.entries)...[TextFormField(controller:controllers[e.key],maxLines:e.key=='description'?3:1,keyboardType:['capacity','units','students'].contains(e.key)?TextInputType.number:TextInputType.text,decoration:InputDecoration(labelText:e.value),validator:(v){if(e.key=='description')return null;if(v==null||v.trim().isEmpty)return 'This field is required.';if(['capacity','units','students'].contains(e.key)&&(int.tryParse(v)==null||int.parse(v)<1))return 'Enter a positive whole number.';if(['start','end'].contains(e.key))return timeValidator(v);return null;}),gap(16)],if(widget.table=='rooms')...[
    DropdownButtonFormField<String>(value:status,decoration:const InputDecoration(labelText:'Room status'),items:['Available','Maintenance'].map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),onChanged:(v)=>setState(()=>status=v!)),gap(16)],
    if(widget.table=='instructors')...[const Text('Available days'),gap(8),Wrap(spacing:6,children:days.map((d)=>FilterChip(label:Text(d),selected:availability.contains(d),onSelected:(v)=>setState((){v?availability.add(d):availability.remove(d);}))).toList()),gap(16)],
    Wrap(spacing:12,runSpacing:12,children:[FilledButton(onPressed:busy?null:save,child:Text(busy?'Saving…':'Save changes')),TextButton(onPressed:busy?null:widget.onCancel,child:const Text('Cancel'))]),
  ]));
}

class ReportPage extends StatefulWidget{
  final WorkspaceState owner;
  const ReportPage({super.key,required this.owner});
  @override
  State<ReportPage> createState()=>_ReportPageState();
}
class _ReportPageState extends State<ReportPage>{
  String instructor='',room='',section='';
  String kind='classes';
  bool allYears=false,allTerms=false;
  WorkspaceState get owner=>widget.owner;
  JsonMap get filters=>{'school_year':allYears?'':owner.year,'semester':allTerms?'':owner.semester,'instructor_id':instructor,'room_id':room,'section_id':section};
  List<JsonMap> get schedules=>owner.records('schedules').where((r)=>(allYears||r['school_year']==owner.year)&&(allTerms||r['semester']==owner.semester)&&(instructor.isEmpty||r['instructor_id'].toString()==instructor)&&(room.isEmpty||r['room_id'].toString()==room)&&(section.isEmpty||r['section_id'].toString()==section)).toList();
  Widget filter(String label,String table,String value,void Function(String) changed)=>SizedBox(width:230,child:DropdownButtonFormField<String>(value:value,isExpanded:true,decoration:InputDecoration(labelText:label),items:[const DropdownMenuItem(value:'',child:Text('All')),if(value.isNotEmpty&&!owner.records(table).any((r)=>r['id'].toString()==value))DropdownMenuItem(value:value,child:const Text('Removed resource')),...owner.records(table).map((r)=>DropdownMenuItem(value:r['id'].toString(),child:Text('${r['name']}',overflow:TextOverflow.ellipsis)))],onChanged:(v)=>setState(()=>changed(v!))));
  @override
  Widget build(BuildContext context){
    final rows=schedules;
    final uniqueUnits=<String,int>{};
    for(final r in rows){uniqueUnits['${r['instructor_id']}-${r['subject_id']}-${r['section_id']}-${r['school_year']}-${r['semester']}']=int.tryParse(owner.name('subjects',r['subject_id'],'units'))??0;}
    final totalUnits=uniqueUnits.values.fold<int>(0,(a,b)=>a+b);
    final teachers=rows.map((r)=>r['instructor_id']).toSet().length;
    final totalHours=rows.fold<double>(0,(sum,r){int minutes(String s){final p=s.split(':');return int.parse(p[0])*60+int.parse(p[1]);}return sum+(minutes(r['end'] as String)-minutes(r['start'] as String))/60*(r['days'] as String).split(',').length;});
    final specs=<String,JsonMap>{
      'classes':{'title':'Class schedule','description':'All classes and assigned resources for your selected academic period.','icon':Icons.calendar_month_outlined,'metrics':['${rows.length} class entries','${rows.map((r)=>r['section_id']).toSet().length} sections','${totalHours.toStringAsFixed(1)} weekly hours (sum)']},
      'instructors':{'title':'Instructor load','description':'Teaching assignments, credit units, and scheduled hours by instructor.','icon':Icons.people_outline,'metrics':['$teachers instructors','$totalUnits assigned units','${teachers==0?'0':(totalUnits/teachers).toStringAsFixed(1)} average units']},
      'rooms':{'title':'Room utilization','description':'Capacity, room status, and usage against a 168-hour weekly window.','icon':Icons.meeting_room_outlined,'metrics':['${rows.map((r)=>r['room_id']).toSet().length} assigned rooms','${totalHours.toStringAsFixed(1)} weekly hours (sum)','Usage per active term']},
      'sections':{'title':'Section schedule','description':'A section-by-section view of subjects, instructors, rooms, and times.','icon':Icons.groups_outlined,'metrics':['${rows.map((r)=>r['section_id']).toSet().length} sections','${rows.map((r)=>r['section_id']).toSet().fold<int>(0,(sum,id)=>sum+(int.tryParse(owner.name('sections',id,'students'))??0))} enrolled students','${rows.fold<int>(0,(sum,r)=>sum+(r['days'] as String).split(',').length)} weekly time blocks']},
    };
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title('Report filters',size:19),gap(16),Wrap(spacing:16,runSpacing:16,children:[filter('Instructor','instructors',instructor,(v)=>instructor=v),filter('Room','rooms',room,(v)=>room=v),filter('Section','sections',section,(v)=>section=v)]),gap(12),Wrap(spacing:12,children:[FilterChip(label:const Text('All school years'),selected:allYears,onSelected:(v)=>setState(()=>allYears=v)),FilterChip(label:const Text('All semesters'),selected:allTerms,onSelected:(v)=>setState(()=>allTerms=v))])])),gap(24),Wrap(spacing:16,runSpacing:16,children:specs.entries.map((e)=>SizedBox(width:270,child:panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(e.value['icon'] as IconData,color:teal,size:30),gap(20),title(e.value['title'] as String,size:20),gap(12),SizedBox(height:80,child:note(e.value['description'] as String)),const Divider(),gap(12),for(final metric in e.value['metrics'] as List<String>)Padding(padding:const EdgeInsets.only(bottom:10),child:Text(metric)),gap(16),SizedBox(width:double.infinity,child:OutlinedButton(onPressed:(){setState(()=>kind=e.key);owner.api.report(e.key,filters);},child:const Text('Preview report ↗')))])))).toList()),gap(24),panel(Wrap(spacing:16,runSpacing:16,crossAxisAlignment:WrapCrossAlignment.center,children:[SizedBox(width:230,child:DropdownButtonFormField<String>(value:kind,decoration:const InputDecoration(labelText:'Selected report'),items:specs.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value['title'] as String))).toList(),onChanged:(v)=>setState(()=>kind=v!))),OutlinedButton.icon(onPressed:()=>owner.api.report(kind,filters),icon:const Icon(Icons.print_outlined),label:const Text('Print')),FilledButton.icon(onPressed:()=>owner.api.report(kind,filters,pdf:true),icon:const Icon(Icons.download_outlined),label:const Text('Export PDF')),OutlinedButton(onPressed:()=>owner.api.report('all',filters,pdf:true),child:const Text('Export PDF (all)'))])),gap(12),note('Reports open in a new tab. Use the report’s Print button for printing or browser Save as PDF. Multi-term hours are sums, not a single calendar week.')]);
  }
}

class AccountPage extends StatefulWidget{
  final Api api;
  final bool admin;
  final VoidCallback onPasswordChanged;
  const AccountPage({super.key,required this.api,required this.admin,required this.onPasswordChanged});
  @override
  State<AccountPage> createState()=>_AccountPageState();
}
class _AccountPageState extends State<AccountPage>{
  final current=TextEditingController(),password=TextEditingController(),confirm=TextEditingController(),username=TextEditingController(),initial=TextEditingController();
  String role='viewer';
  String? message;
  bool error=false,busy=false;
  @override
  void dispose(){for(final c in[current,password,confirm,username,initial]){c.dispose();}super.dispose();}
  Future<void> submit(bool account)async{
    if(busy)return;
    if(!account&&(password.text!=confirm.text||password.text.length<12)){setState((){message='Use at least 12 characters and match the password confirmation.';error=true;});return;}
    setState((){busy=true;message=null;});
    try{await widget.api.request('POST',account?'users':'password',account?{'username':username.text.trim(),'password':initial.text,'role':role}:{'current':current.text,'password':password.text});if(account){username.clear();initial.clear();if(mounted)setState((){message='User created with $role access.';error=false;});}else{widget.onPasswordChanged();}}
    catch(e){if(mounted)setState((){message=e.toString();error=true;});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(message!=null)...[notice(message!,error:error),gap()],Wrap(spacing:24,runSpacing:24,children:[SizedBox(width:380,child:panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title('Change password',size:20),gap(12),note('Changing your password signs out all sessions.'),gap(20),TextField(controller:current,obscureText:true,decoration:const InputDecoration(labelText:'Current password')),gap(),TextField(controller:password,obscureText:true,decoration:const InputDecoration(labelText:'New password · 12+ characters')),gap(),TextField(controller:confirm,obscureText:true,decoration:const InputDecoration(labelText:'Confirm new password')),gap(24),FilledButton(onPressed:busy?null:()=>submit(false),child:const Text('Update password'))]))),if(widget.admin)SizedBox(width:380,child:panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title('Create user',size:20),gap(12),note('Admin: all actions. Scheduler: schedules. Viewer: read and report.'),gap(20),TextField(controller:username,decoration:const InputDecoration(labelText:'Username')),gap(),TextField(controller:initial,obscureText:true,decoration:const InputDecoration(labelText:'Initial password · 12+ characters')),gap(),DropdownButtonFormField<String>(value:role,decoration:const InputDecoration(labelText:'Role'),items:['viewer','scheduler','admin'].map((r)=>DropdownMenuItem(value:r,child:Text(r))).toList(),onChanged:(v)=>setState(()=>role=v!)),gap(24),FilledButton(onPressed:busy?null:()=>submit(true),child:const Text('Create user'))])))] )]);
}
