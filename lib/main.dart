import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:adhan_dart/adhan_dart.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

final FlutterLocalNotificationsPlugin prayerNotifications = FlutterLocalNotificationsPlugin();
const AndroidNotificationChannel prayerChannel = AndroidNotificationChannel(
  'prayer_alerts', 'تنبيهات الصلاة',
  description: 'تنبيه قبل الصلاة وعند دخول وقتها',
  importance: Importance.max, playSound: true,
);
Future<void> initPrayerNotifications() async {
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  await prayerNotifications.initialize(const InitializationSettings(android: android));
  await prayerNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(prayerChannel);
}
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initPrayerNotifications();
  runApp(const MawaqitApp());
}
const gold = Color(0xFFD6B15E), bg = Color(0xFF090B0E), panel = Color(0xFF171A20);
const adhanVoices = ['محمد صديق المنشاوي','محمود خليل الحصري','نصر الدين طوبار','مشاري راشد العفاسي','ناصر القطامي','عبدالباسط عبدالصمد','سعد الغامدي'];
const Map<String,String> adhanRawResources = {
  'محمد صديق المنشاوي':'adhan_minshawi',
  'محمود خليل الحصري':'adhan_hussary',
  'نصر الدين طوبار':'adhan_toubar',
  'مشاري راشد العفاسي':'adhan_mishary',
  'ناصر القطامي':'adhan_qatami',
  'عبدالباسط عبدالصمد':'adhan_abdulbasit',
};
String adhanChannelId(String voice) => 'adhan_full_${adhanRawResources[voice] ?? 'default'}';


class City {
  final String name; final double lat, lon;
  const City(this.name,this.lat,this.lon);
}
const cities = <City>[
 City('القاهرة',30.0444,31.2357),City('الجيزة',30.0131,31.2089),City('الإسكندرية',31.2001,29.9187),
 City('القليوبية',30.3292,31.2168),City('البحيرة',30.8481,30.3436),City('كفر الشيخ',31.1107,30.9388),
 City('الغربية',30.8754,31.0335),City('المنوفية',30.5972,30.9876),City('الدقهلية',31.0364,31.3807),
 City('دمياط',31.4175,31.8144),City('الشرقية',30.5877,31.5020),City('الإسماعيلية',30.5965,32.2715),
 City('بورسعيد',31.2653,32.3019),City('السويس',29.9668,32.5498),City('شمال سيناء',31.1310,33.7984),
 City('جنوب سيناء',28.1099,33.5800),City('بني سويف',29.0661,31.0994),City('الفيوم',29.3084,30.8428),
 City('المنيا',28.1099,30.7503),City('أسيوط',27.1783,31.1859),City('سوهاج',26.5591,31.6957),
 City('قنا',26.1551,32.7160),City('الأقصر',25.6872,32.6396),City('أسوان',24.0889,32.8998),
 City('البحر الأحمر',27.2579,33.8116),City('الوادي الجديد',25.4500,30.5500),City('مطروح',31.3543,27.2373),
];

class MawaqitApp extends StatelessWidget {
 const MawaqitApp({super.key});
 @override Widget build(BuildContext context)=>MaterialApp(debugShowCheckedModeBanner:false,title:'نور الصلاة',
  theme:ThemeData.dark().copyWith(scaffoldBackgroundColor:bg,colorScheme:const ColorScheme.dark(primary:gold,surface:panel)),
  home:const PrayerHome());
}
class PrayerHome extends StatefulWidget { const PrayerHome({super.key}); @override State<PrayerHome> createState()=>_PrayerHomeState(); }
class _PrayerHomeState extends State<PrayerHome>{
 City selected=cities[0]; Map<String,DateTime> times={}; Timer? ticker; DateTime now=DateTime.now(); bool locating=false; String? message; bool tenMinuteAlert=true; bool prayerAlert=true; int _tab=0;
 final names=const ['الفجر','الشروق','الظهر','العصر','المغرب','العشاء'];
 @override void initState(){super.initState();_load();_loadAlertSettings();_calculate();ticker=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState(()=>now=DateTime.now());});}
 @override void dispose(){ticker?.cancel();super.dispose();}
 Future<void> _load()async{final p=await SharedPreferences.getInstance();final s=p.getString('city');if(s!=null&&cities.any((c)=>c.name==s)){selected=cities.firstWhere((c)=>c.name==s);_calculate();}}
 Future<void> _loadAlertSettings() async {
  final p=await SharedPreferences.getInstance();
  tenMinuteAlert=p.getBool('tenMinuteAlert')??true;
  prayerAlert=p.getBool('prayerAlert')??true;
  if(mounted)setState((){});
}
Future<void> _saveAlertSettings() async {
  final p=await SharedPreferences.getInstance();
  await p.setBool('tenMinuteAlert',tenMinuteAlert);
  await p.setBool('prayerAlert',prayerAlert);
  await _schedulePrayerAlerts();
}
Future<void> _schedulePrayerAlerts() async {
  await prayerNotifications.cancelAll();
  final prefs=await SharedPreferences.getInstance();
  final voice=prefs.getString('selectedAdhanVoice') ?? 'محمد صديق المنشاوي';
  final rawSound=adhanRawResources[voice];
  final fullChannelId=adhanChannelId(voice);
  final android=prayerNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  if(rawSound!=null){
    await android?.createNotificationChannel(AndroidNotificationChannel(
      fullChannelId, 'الأذان الكامل - $voice',
      description:'تشغيل تسجيل الأذان المختار عند دخول وقت الصلاة',
      importance:Importance.max, playSound:true,
      sound:RawResourceAndroidNotificationSound(rawSound),
      audioAttributesUsage:AudioAttributesUsage.alarm,
      enableVibration:true,
    ));
  }
  final reminderDetails=NotificationDetails(android:AndroidNotificationDetails(
    prayerChannel.id, prayerChannel.name,
    channelDescription:prayerChannel.description,
    importance:Importance.max, priority:Priority.max,
    category:AndroidNotificationCategory.reminder,
    visibility:NotificationVisibility.public,
    playSound:true,
  ));
  final adhanDetails=NotificationDetails(android:AndroidNotificationDetails(
    fullChannelId, 'الأذان الكامل - $voice',
    channelDescription:'تشغيل تسجيل الأذان المختار عند دخول وقت الصلاة',
    importance:Importance.max, priority:Priority.max,
    category:AndroidNotificationCategory.alarm,
    visibility:NotificationVisibility.public,
    fullScreenIntent:true, playSound:true,
    audioAttributesUsage:AudioAttributesUsage.alarm,
  ));
  final now=DateTime.now();
  for(var offset=0;offset<3;offset++){
    final day=DateTime(now.year,now.month,now.day+offset);
    final calc=PrayerTimes(
      coordinates:Coordinates(selected.lat,selected.lon),
      date:day,
      calculationParameters:CalculationMethodParameters.egyptian()..madhab=Madhab.shafi,
    );
    final prayers=<String,DateTime>{
      'الفجر':calc.fajr.toLocal(),'الظهر':calc.dhuhr.toLocal(),
      'العصر':calc.asr.toLocal(),'المغرب':calc.maghrib.toLocal(),
      'العشاء':calc.isha.toLocal(),
    };
    var index=0;
    for(final entry in prayers.entries){
      final id=day.year*100000+day.month*1000+day.day*10+index*2;
      final before=entry.value.subtract(const Duration(minutes:10));
      if(tenMinuteAlert&&before.isAfter(now)){
        await prayerNotifications.zonedSchedule(id,'اقترب موعد صلاة ${entry.key}',
          'متبقي 10 دقائق على الأذان',tz.TZDateTime.from(before,tz.local),reminderDetails,
          androidScheduleMode:AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
      }
      if(prayerAlert&&entry.value.isAfter(now)){
        await prayerNotifications.zonedSchedule(id+1,'حان الآن وقت صلاة ${entry.key}',
          'حان وقت الصلاة',tz.TZDateTime.from(entry.value,tz.local),adhanDetails,
          androidScheduleMode:AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
      }
      index++;
    }
  }
}
Future<void> _choose(City c)async{setState(()=>selected=c);final p=await SharedPreferences.getInstance();await p.setString('city',c.name);_calculate();await _schedulePrayerAlerts();}
 double rad(double x)=>x*math.pi/180; double deg(double x)=>x*180/math.pi;
 DateTime at(DateTime d,double minutes)=>DateTime(d.year,d.month,d.day).add(Duration(minutes:minutes.round()));
 DateTime solar(DateTime d,double lat,double lon,double angle,{bool morning=false,bool asr=false}){
  final n=d.difference(DateTime(d.year,1,1)).inDays+1,g=2*math.pi/365*(n-1);
  final eq=229.18*(.000075+.001868*math.cos(g)-.032077*math.sin(g)-.014615*math.cos(2*g)-.040849*math.sin(2*g));
  final dec=.006918-.399912*math.cos(g)+.070257*math.sin(g)-.006758*math.cos(2*g)+.000907*math.sin(2*g)-.002697*math.cos(3*g)+.00148*math.sin(3*g);
  final noon=12-lon/15-eq/60; double h;
  if(asr){final alt=math.atan(1/(1+math.tan(rad((lat-deg(dec)).abs()))));final c=(math.sin(math.pi/2-alt)-math.sin(rad(lat))*math.sin(dec))/(math.cos(rad(lat))*math.cos(dec));h=deg(math.acos(c.clamp(-1.0,1.0)));}
  else{final c=(math.sin(rad(angle))-math.sin(rad(lat))*math.sin(dec))/(math.cos(rad(lat))*math.cos(dec));h=deg(math.acos(c.clamp(-1.0,1.0)));}
  return at(d,(noon+(morning?-h/15:h/15))*60);
 }
 void _calculate(){
  final d=DateTime.now();
  final coordinates=Coordinates(selected.lat,selected.lon);
  final parameters=CalculationMethodParameters.egyptian()..madhab=Madhab.shafi;
  final calculated=PrayerTimes(
   coordinates:coordinates,
   date:d,
   calculationParameters:parameters,
  );
  final updated=<String,DateTime>{
   'الفجر':calculated.fajr.toLocal(),
   'الشروق':calculated.sunrise.toLocal(),
   'الظهر':calculated.dhuhr.toLocal(),
   'العصر':calculated.asr.toLocal(),
   'المغرب':calculated.maghrib.toLocal(),
   'العشاء':calculated.isha.toLocal(),
  };
  if(mounted){setState(()=>times=updated);}else{times=updated;} _schedulePrayerAlerts();
 }

 Future<void> _locate()async{setState(()=>locating=true);try{
  if(!await Geolocator.isLocationServiceEnabled())throw Exception('فعّل خدمة الموقع.');
  var p=await Geolocator.checkPermission();if(p==LocationPermission.denied)p=await Geolocator.requestPermission();
  if(p==LocationPermission.denied||p==LocationPermission.deniedForever)throw Exception('اسمح للتطبيق باستخدام الموقع.');
  final pos=await Geolocator.getCurrentPosition();final c=cities.reduce((a,b){
   final da=math.pow(a.lat-pos.latitude,2)+math.pow(a.lon-pos.longitude,2),db=math.pow(b.lat-pos.latitude,2)+math.pow(b.lon-pos.longitude,2);return da<db?a:b;});
  await _choose(c);message='تم اختيار أقرب مدينة: ${c.name}';
 }catch(e){message=e.toString().replaceFirst('Exception: ','');}finally{if(mounted)setState(()=>locating=false);}}
 DateTime? get next{for(final n in names.where((x)=>x!='الشروق')){final t=times[n];if(t!=null&&t.isAfter(now))return t;}return times['الفجر']?.add(const Duration(days:1));}
 String get nextName{for(final n in names.where((x)=>x!='الشروق')){if(times[n]?.isAfter(now)??false)return n;}return 'الفجر';}
 String fmt(DateTime? d)=>d==null?'--:--':DateFormat('hh:mm a').format(d);
 @override Widget build(BuildContext context){
  final t=next,remain=t==null?Duration.zero:t.difference(now);
  final counter='${remain.inHours.toString().padLeft(2,'0')}:${(remain.inMinutes%60).toString().padLeft(2,'0')}:${(remain.inSeconds%60).toString().padLeft(2,'0')}';
   return Directionality(
    textDirection: ui.TextDirection.rtl,
    child: Scaffold(
     appBar: AppBar(
      backgroundColor: bg,
      centerTitle: true,
      title: const Text('نور الصلاة', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
      actions: [
       IconButton(
        tooltip: 'إعدادات التنبيهات',
        icon: const Icon(Icons.notifications_active, color: gold),
        onPressed: () => Navigator.push(context, MaterialPageRoute(
         builder: (_) => AlertSettingsPage(
          tenMinuteAlert: tenMinuteAlert,
          prayerAlert: prayerAlert,
          onChanged: (a, b) async {
           tenMinuteAlert = a;
           prayerAlert = b;
           await _saveAlertSettings();
          },
          onVoiceChanged: _schedulePrayerAlerts,
         ),
        )),
       ),
       IconButton(
        tooltip: 'اتجاه القبلة',
        icon: const Icon(Icons.explore, color: gold),
        onPressed: () => Navigator.push(context, MaterialPageRoute(
         builder: (_) => QiblaPage(city: selected),
        )),
       ),
      ],
     ),
   body:SafeArea(child:_tab==0?ListView(padding:const EdgeInsets.all(18),children:[
    Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF282316),panel]),borderRadius:BorderRadius.circular(22),border:Border.all(color:gold.withOpacity(.35))),
     child:Column(children:[Text(DateFormat('d/M/yyyy').format(now),style:const TextStyle(color:Colors.white70)),const SizedBox(height:8),
      Text(selected.name,style:const TextStyle(color:gold,fontSize:24,fontWeight:FontWeight.bold)),const SizedBox(height:18),
      const Text('الصلاة القادمة',style:TextStyle(color:Colors.white70)),Text(nextName,style:const TextStyle(color:gold,fontSize:30,fontWeight:FontWeight.bold)),
      Text(counter,style:const TextStyle(fontSize:32,fontWeight:FontWeight.w600,letterSpacing:2)),const Text('الوقت المتبقي',style:TextStyle(color:Colors.white54,fontSize:12))])),
    const SizedBox(height:18),...names.map((n)=>Container(margin:const EdgeInsets.only(bottom:9),padding:const EdgeInsets.symmetric(horizontal:18,vertical:15),
     decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15)),child:Row(children:[Icon(n=='الشروق'?Icons.wb_sunny_outlined:Icons.mosque,color:gold),
      const SizedBox(width:12),Expanded(child:Text(n,style:const TextStyle(fontSize:17))),Text(fmt(times[n]),style:const TextStyle(color:gold,fontSize:17,fontWeight:FontWeight.bold))]))),
    OutlinedButton.icon(onPressed:locating?null:_locate,icon:locating?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.my_location),
     label:const Text('تحديد موقعي تلقائيًا'),style:OutlinedButton.styleFrom(foregroundColor:gold,side:const BorderSide(color:gold))),
    const SizedBox(height:12),DropdownButtonFormField<City>(value:selected,dropdownColor:panel,decoration:const InputDecoration(labelText:'اختر المحافظة / المدينة',border:OutlineInputBorder()),
     items:cities.map((c)=>DropdownMenuItem(value:c,child:Text(c.name))).toList(),onChanged:(c){if(c!=null)_choose(c);}),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(message!,style:const TextStyle(color:gold))),
    const SizedBox(height:18),const Center(child:Text('المواقيت الحالية تقديرية وتحتاج اعتماد طريقة الحساب وضبطها قبل الاستخدام الرسمي.',style:TextStyle(color:Colors.white38,fontSize:11),textAlign:TextAlign.center))
   ]):_tab==1?const QuranLibraryPage():_tab==2?const AzkarPage():_tab==3?QiblaPage(city:selected):AlertSettingsPage(tenMinuteAlert:tenMinuteAlert,prayerAlert:prayerAlert,onChanged:(a,b)async{tenMinuteAlert=a;prayerAlert=b;await _saveAlertSettings();},onVoiceChanged:_schedulePrayerAlerts)),
   bottomNavigationBar:NavigationBar(backgroundColor:panel,indicatorColor:gold.withOpacity(.18),selectedIndex:_tab,onDestinationSelected:(v)=>setState(()=>_tab=v),destinations:const [
    NavigationDestination(icon:Icon(Icons.access_time),selectedIcon:Icon(Icons.access_time_filled,color:gold),label:'الصلاة'),
    NavigationDestination(icon:Icon(Icons.menu_book_outlined),selectedIcon:Icon(Icons.menu_book,color:gold),label:'القرآن'),
    NavigationDestination(icon:Icon(Icons.favorite_border),selectedIcon:Icon(Icons.favorite,color:gold),label:'الأذكار'),
    NavigationDestination(icon:Icon(Icons.explore_outlined),selectedIcon:Icon(Icons.explore,color:gold),label:'القبلة'),
    NavigationDestination(icon:Icon(Icons.settings_outlined),selectedIcon:Icon(Icons.settings,color:gold),label:'الإعدادات'),
   ])));
 }
}

class QuranLibraryPage extends StatefulWidget {
 const QuranLibraryPage({super.key});
 @override State<QuranLibraryPage> createState()=>_QuranLibraryPageState();
}
class _QuranLibraryPageState extends State<QuranLibraryPage> {
 static const List<(String,String)> quranReciters=[
  ('محمد صديق المنشاوي','المنشاوي'),
  ('محمود خليل الحصري','الحصري'),
  ('عبدالباسط عبدالصمد','عبدالباسط'),
  ('مشاري راشد العفاسي','مشاري العفاسي'),
  ('سعد الغامدي','سعد الغامدي'),
  ('ناصر القطامي','ناصر القطامي'),
 ];
 final AudioPlayer _quranPlayer=AudioPlayer();
 String _selectedReciter='محمود خليل الحصري';
 String? _playingSurah;
 bool _audioLoading=false;
 bool _audioPlaying=false;
 String? _audioError;
 @override void dispose(){_quranPlayer.dispose();super.dispose();}
 Future<Map<String,dynamic>> _getJson(String url) async {
  final client=HttpClient()..connectionTimeout=const Duration(seconds:15);
  try {
   final request=await client.getUrl(Uri.parse(url));
   request.headers.set(HttpHeaders.userAgentHeader,'NoorAlSalah/1.0');
   final response=await request.close().timeout(const Duration(seconds:20));
   final body=await response.transform(utf8.decoder).join();
   if(response.statusCode<200||response.statusCode>=300)throw HttpException('HTTP ${response.statusCode}');
   return jsonDecode(body) as Map<String,dynamic>;
  } finally {client.close(force:true);}
 }
 Future<void> _playSurah(int number,String name) async {
  if(_audioLoading)return;
  setState(() {_audioLoading=true;_audioError=null;_playingSurah=name;});
  try {
   final query=Uri.encodeQueryComponent(quranReciters.firstWhere((r)=>r.$1==_selectedReciter).$2);
   final reciters=await _getJson('https://api.mp3quran.net/v4/reciters?q=$query');
   final reciterRows=(reciters['data'] as List?)?.cast<Map<String,dynamic>>()??[];
   if(reciterRows.isEmpty)throw Exception('لم نعثر على تسجيل لهذا القارئ.');
   final reciterCode=reciterRows.first['code'] as String;
   final recitations=await _getJson('https://api.mp3quran.net/v4/recitations?reciter=${Uri.encodeQueryComponent(reciterCode)}&riwayah=hafs_an_asim');
   final rows=(recitations['data'] as List?)?.cast<Map<String,dynamic>>()??[];
   if(rows.isEmpty)throw Exception('لا توجد رواية حفص متاحة لهذا القارئ.');
   final available=rows.firstWhere((r){
    final coverage=r['coverage'] as Map<String,dynamic>?;
    return (coverage?['surahs'] as List?)?.contains(number)??false;
   },orElse:()=>rows.first);
   final code=available['code'] as String;
   final audio=await _getJson('https://api.mp3quran.net/v4/recitations/$code/surahs/$number');
   final data=audio['data'] as Map<String,dynamic>;
   final files=data['files'] as Map<String,dynamic>;
   final original=files['mp3_64'] as Map<String,dynamic>? ?? files['original'] as Map<String,dynamic>?;
   final url=original?['url'] as String?;
   if(url==null||url.isEmpty)throw Exception('التسجيل غير متاح لهذه السورة.');
   await _quranPlayer.stop();
   await _quranPlayer.play(UrlSource(url));
   if(mounted)setState(() {_audioLoading=false;_audioPlaying=true;_audioError=null;});
  } catch(e) {
   if(mounted)setState(() {_audioLoading=false;_audioPlaying=false;_audioError='تعذر تشغيل السورة. تأكد من الإنترنت أو جرّب قارئًا آخر.';});
  }
 }
 Future<void> _stopQuran() async {
  await _quranPlayer.stop();
  if(mounted)setState(()=>_audioPlaying=false);
 }
 static const List<(String,int,String)> surahs=[
  ('الفاتحة',7,'مكية'),('البقرة',286,'مدنية'),('آل عمران',200,'مدنية'),('النساء',176,'مدنية'),('المائدة',120,'مدنية'),('الأنعام',165,'مكية'),('الأعراف',206,'مكية'),('الأنفال',75,'مدنية'),('التوبة',129,'مدنية'),('يونس',109,'مكية'),('هود',123,'مكية'),('يوسف',111,'مكية'),('الرعد',43,'مدنية'),('إبراهيم',52,'مكية'),('الحجر',99,'مكية'),('النحل',128,'مكية'),('الإسراء',111,'مكية'),('الكهف',110,'مكية'),('مريم',98,'مكية'),('طه',135,'مكية'),('الأنبياء',112,'مكية'),('الحج',78,'مدنية'),('المؤمنون',118,'مكية'),('النور',64,'مدنية'),('الفرقان',77,'مكية'),('الشعراء',227,'مكية'),('النمل',93,'مكية'),('القصص',88,'مكية'),('العنكبوت',69,'مكية'),('الروم',60,'مكية'),('لقمان',34,'مكية'),('السجدة',30,'مكية'),('الأحزاب',73,'مدنية'),('سبأ',54,'مكية'),('فاطر',45,'مكية'),('يس',83,'مكية'),('الصافات',182,'مكية'),('ص',88,'مكية'),('الزمر',75,'مكية'),('غافر',85,'مكية'),('فصلت',54,'مكية'),('الشورى',53,'مكية'),('الزخرف',89,'مكية'),('الدخان',59,'مكية'),('الجاثية',37,'مكية'),('الأحقاف',35,'مكية'),('محمد',38,'مدنية'),('الفتح',29,'مدنية'),('الحجرات',18,'مدنية'),('ق',45,'مكية'),('الذاريات',60,'مكية'),('الطور',49,'مكية'),('النجم',62,'مكية'),('القمر',55,'مكية'),('الرحمن',78,'مدنية'),('الواقعة',96,'مكية'),('الحديد',29,'مدنية'),('المجادلة',22,'مدنية'),('الحشر',24,'مدنية'),('الممتحنة',13,'مدنية'),('الصف',14,'مدنية'),('الجمعة',11,'مدنية'),('المنافقون',11,'مدنية'),('التغابن',18,'مدنية'),('الطلاق',12,'مدنية'),('التحريم',12,'مدنية'),('الملك',30,'مكية'),('القلم',52,'مكية'),('الحاقة',52,'مكية'),('المعارج',44,'مكية'),('نوح',28,'مكية'),('الجن',28,'مكية'),('المزمل',20,'مكية'),('المدثر',56,'مكية'),('القيامة',40,'مكية'),('الإنسان',31,'مدنية'),('المرسلات',50,'مكية'),('النبأ',40,'مكية'),('النازعات',46,'مكية'),('عبس',42,'مكية'),('التكوير',29,'مكية'),('الانفطار',19,'مكية'),('المطففين',36,'مكية'),('الانشقاق',25,'مكية'),('البروج',22,'مكية'),('الطارق',17,'مكية'),('الأعلى',19,'مكية'),('الغاشية',26,'مكية'),('الفجر',30,'مكية'),('البلد',20,'مكية'),('الشمس',15,'مكية'),('الليل',21,'مكية'),('الضحى',11,'مكية'),('الشرح',8,'مكية'),('التين',8,'مكية'),('العلق',19,'مكية'),('القدر',5,'مكية'),('البينة',8,'مدنية'),('الزلزلة',8,'مدنية'),('العاديات',11,'مكية'),('القارعة',11,'مكية'),('التكاثر',8,'مكية'),('العصر',3,'مكية'),('الهمزة',9,'مكية'),('الفيل',5,'مكية'),('قريش',4,'مكية'),('الماعون',7,'مكية'),('الكوثر',3,'مكية'),('الكافرون',6,'مكية'),('النصر',3,'مدنية'),('المسد',5,'مكية'),('الإخلاص',4,'مكية'),('الفلق',5,'مكية'),('الناس',6,'مكية')
 ];
 String query='';
 Future<void> _openSurah(BuildContext context,int number,(String,int,String) info) async {
  try {
   final raw=await rootBundle.loadString('assets/quran/$number.json');
   final data=jsonDecode(raw) as Map<String,dynamic>;
   final verses=(data['verses'] as List).cast<Map<String,dynamic>>();
   if(!context.mounted)return;
   showDialog(
    context: context,
    builder: (dialogContext) => Directionality(
     textDirection: ui.TextDirection.rtl,
     child: AlertDialog(
      backgroundColor: panel,
      title: Text(info.$1,style: const TextStyle(color: gold,fontWeight: FontWeight.bold)),
      content: SizedBox(
       width: double.maxFinite,
       height: MediaQuery.of(dialogContext).size.height * .65,
       child: Column(
        children: [
         const Text('نص القرآن الكريم بالرسم العثماني — رواية حفص عن عاصم',
          style: TextStyle(color: Colors.white54,fontSize: 11),textAlign: TextAlign.center),
         const SizedBox(height: 10),
         Expanded(
          child: SingleChildScrollView(
           child: SelectableText(
            verses.asMap().entries.map((entry) => '${entry.value['text']} ۞ ${entry.key+1} ۞').join('  '),
            textAlign: TextAlign.justify,
            style: const TextStyle(color: Colors.white,fontSize: 23,height: 2.0,fontFamily: 'serif'),
           ),
          ),
         ),
         const SizedBox(height: 6),
         const Text('المصدر: Tanzil.net — نص منقول دون تغيير، وفق رخصة CC BY 3.0',
          style: TextStyle(color: Colors.white38,fontSize: 10),textAlign: TextAlign.center),
        ],
       ),
      ),
      actions: [
       TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        child: const Text('إغلاق',style: TextStyle(color: gold)),
       ),
      ],
     ),
    ),
   );
  } catch(e) {
   if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر فتح السورة. سيتم إصلاح ملفات المصحف في التحديث القادم.')));
  }
 }
 @override Widget build(BuildContext context){
  final q=query.trim();
  final filtered=surahs.asMap().entries.where((e)=>e.value.$1.contains(q)||'${e.key+1}'.contains(q)).toList();
  return Directionality(textDirection:ui.TextDirection.rtl,child:Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(18,18,18,8),child:Container(width:double.infinity,padding:const EdgeInsets.all(20),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF302817),panel]),borderRadius:BorderRadius.circular(22),border:Border.all(color:gold)),child:const Column(children:[Icon(Icons.menu_book,color:gold,size:42),SizedBox(height:8),Text('القرآن الكريم',style:TextStyle(color:gold,fontSize:24,fontWeight:FontWeight.bold)),Text('المصحف كاملًا — 114 سورة و 6236 آية',style:TextStyle(color:Colors.white70))]))),
   Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:8),child:TextField(onChanged:(v)=>setState(()=>query=v),decoration:InputDecoration(hintText:'ابحث باسم السورة أو رقمها',prefixIcon:const Icon(Icons.search,color:gold),filled:true,fillColor:panel,border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none)))),
   Padding(padding:const EdgeInsets.fromLTRB(18,4,18,8),child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('استمع إلى القرآن الكريم',style:TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:16)),
    const SizedBox(height:8),
    DropdownButtonFormField<String>(value:_selectedReciter,dropdownColor:panel,decoration:const InputDecoration(labelText:'اختر القارئ',border:OutlineInputBorder(),contentPadding:EdgeInsets.symmetric(horizontal:10,vertical:6)),items:quranReciters.map((r)=>DropdownMenuItem(value:r.$1,child:Text(r.$1))).toList(),onChanged:_audioLoading?null:(v){if(v!=null)setState(()=>_selectedReciter=v);}),
    const SizedBox(height:8),
    Row(children:[
     Expanded(child:Text(_audioLoading?'جارٍ تجهيز التلاوة...':_playingSurah==null?'اختر سورة واضغط علامة التشغيل':_audioPlaying?'تُشغّل الآن: $_playingSurah':'آخر سورة: $_playingSurah',style:const TextStyle(color:Colors.white70,fontSize:12))),
     if(_audioLoading)const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2,color:gold)),
     if(_audioPlaying)IconButton(onPressed:_stopQuran,icon:const Icon(Icons.stop_circle,color:gold,size:30),tooltip:'إيقاف'),
    ]),
    if(_audioError!=null)Text(_audioError!,style:const TextStyle(color:Colors.orangeAccent,fontSize:12)),
    const Text('التشغيل يحتاج اتصالًا بالإنترنت حاليًا. تنزيل السور للاستماع دون إنترنت سيُضاف بعد اختبار التشغيل.',style:TextStyle(color:Colors.white38,fontSize:10)),
   ]))),
   Expanded(child:ListView.builder(padding:const EdgeInsets.fromLTRB(18,4,18,18),itemCount:filtered.length,itemBuilder:(context,index){
    final entry=filtered[index];final number=entry.key+1;final s=entry.value;
    return Card(color:panel,margin:const EdgeInsets.only(bottom:8),child:ListTile(
     leading:Container(width:42,height:42,alignment:Alignment.center,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold.withOpacity(.7))),child:Text('$number',style:const TextStyle(color:gold,fontWeight:FontWeight.bold))),
     title:Text(s.$1,style:const TextStyle(color:gold,fontSize:18,fontWeight:FontWeight.bold)),
     subtitle:Text('${s.$2} آية • سورة ${s.$3}',style:const TextStyle(color:Colors.white60)),
     trailing:IconButton(tooltip:'تشغيل تلاوة السورة',icon:Icon(_audioPlaying&&_playingSurah==s.$1?Icons.graphic_eq:Icons.play_circle_outline,color:gold,size:30),onPressed:()=>_playSurah(number,s.$1)),
     onTap:()=>_openSurah(context,number,s),
    ));
   })),
  ]));
 }
}
class AzkarPage extends StatefulWidget {
 const AzkarPage({super.key});
 @override State<AzkarPage> createState()=>_AzkarPageState();
}
class _AzkarPageState extends State<AzkarPage> {
 static const items = <(String,String,int)>[
  ('أذكار الصباح','أصبحنا وأصبح الملك لله، والحمد لله، لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير. رب أسألك خير ما في هذا اليوم وخير ما بعده، وأعوذ بك من شر ما في هذا اليوم وشر ما بعده.',1),
  ('أذكار الصباح','اللهم بك أصبحنا وبك أمسينا وبك نحيا وبك نموت وإليك النشور.',1),
  ('أذكار الصباح','رضيت بالله ربًا، وبالإسلام دينًا، وبمحمد ﷺ نبيًا.',3),
  ('أذكار الصباح','سبحان الله وبحمده.',100),
  ('أذكار المساء','أمسينا وأمسى الملك لله، والحمد لله، لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير. رب أسألك خير ما في هذه الليلة وخير ما بعدها، وأعوذ بك من شر ما في هذه الليلة وشر ما بعدها.',1),
  ('أذكار المساء','اللهم بك أمسينا وبك أصبحنا وبك نحيا وبك نموت وإليك المصير.',1),
  ('أذكار المساء','رضيت بالله ربًا، وبالإسلام دينًا، وبمحمد ﷺ نبيًا.',3),
  ('أذكار المساء','سبحان الله وبحمده.',100),
  ('بعد الصلاة','أستغفر الله، أستغفر الله، أستغفر الله. اللهم أنت السلام ومنك السلام، تباركت يا ذا الجلال والإكرام.',1),
  ('بعد الصلاة','سبحان الله.',33),
  ('بعد الصلاة','الحمد لله.',33),
  ('بعد الصلاة','الله أكبر.',33),
  ('قبل النوم','باسمك اللهم أموت وأحيا.',1),
  ('قبل النوم','اللهم قني عذابك يوم تبعث عبادك.',3),
  ('قبل النوم','سبحان الله.',33),
  ('قبل النوم','الحمد لله.',33),
  ('قبل النوم','الله أكبر.',34),
 ];
 final Map<int,int> counts={};
 String category='أذكار الصباح';
 @override Widget build(BuildContext context)=>Directionality(
  textDirection:ui.TextDirection.rtl,
  child:ListView(padding:const EdgeInsets.all(18),children:[
   Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF302817),panel]),borderRadius:BorderRadius.circular(22),border:Border.all(color:gold)),child:const Column(children:[Icon(Icons.favorite,color:gold,size:44),SizedBox(height:10),Text('الأذكار',style:TextStyle(color:gold,fontSize:24,fontWeight:FontWeight.bold)),Text('طمأنينة وذكر لله',style:TextStyle(color:Colors.white70))])),
   const SizedBox(height:14),
   Wrap(spacing:8,runSpacing:8,children:['أذكار الصباح','أذكار المساء','بعد الصلاة','قبل النوم'].map((c)=>ChoiceChip(label:Text(c),selected:category==c,selectedColor:gold,onSelected:(_)=>setState(()=>category=c),labelStyle:TextStyle(color:category==c?bg:Colors.white))).toList()),
   const SizedBox(height:14),
   ...items.asMap().entries.where((e)=>e.value.$1==category).map((entry){
    final i=entry.key;final item=entry.value;final count=counts[i]??0;final done=count>=item.$3;
    return Card(color:panel,margin:const EdgeInsets.only(bottom:12),child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
     Text(item.$2,style:const TextStyle(fontSize:17,height:1.9,color:Colors.white)),
     const SizedBox(height:12),
     Row(children:[
      Text('التكرار: $count / ${item.$3}',style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
      const Spacer(),
      IconButton(tooltip:'إعادة العداد',onPressed:()=>setState(()=>counts[i]=0),icon:const Icon(Icons.refresh,color:Colors.white70)),
      FilledButton(onPressed:done?null:()=>setState(()=>counts[i]=count+1),style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg),child:Text(done?'تم ✓':'تسبيح +1')),
     ])
    ])));
   }),
   const SizedBox(height:8),
   const Text('الأذكار المعروضة مختارة من الأذكار المشهورة، ويُستحسن مراجعة النصوص والتخريج قبل اعتمادها كمرجع ديني.',style:TextStyle(color:Colors.white38,fontSize:11,height:1.6),textAlign:TextAlign.center),
  ]),
 );
}
class QiblaPage extends StatelessWidget {
  final City city;
  const QiblaPage({super.key, required this.city});

  double get qiblaBearing {
    const kaabaLat = 21.4225;
    const kaabaLon = 39.8262;
    final lat1 = city.lat * math.pi / 180;
    final lat2 = kaabaLat * math.pi / 180;
    final dLon = (kaabaLon - city.lon) * math.pi / 180;
    final y = math.sin(dLon);
    final x = math.cos(lat1) * math.tan(lat2) - math.sin(lat1) * math.cos(dLon);
    final angle = math.atan2(y, x) * 180 / math.pi;
    return (angle + 360) % 360;
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: ui.TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('اتجاه القبلة', style: TextStyle(color: gold))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.mosque, color: gold, size: 54),
            const SizedBox(height: 12),
            Text(city.name, style: const TextStyle(color: Colors.white70, fontSize: 18)),
            const SizedBox(height: 8),
            Text('اتجاه القبلة: ${qiblaBearing.toStringAsFixed(1)}° من الشمال',
              style: const TextStyle(color: gold, fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 30),
            StreamBuilder<CompassEvent?>(
              stream: FlutterCompass.events,
              builder: (context, snapshot) {
                final heading = snapshot.data?.heading;
                if (heading == null) {
                  return const Column(children: [
                    Icon(Icons.compass_calibration, color: gold, size: 92),
                    SizedBox(height: 16),
                    Text('البوصلة غير متاحة على هذا الهاتف أو تحتاج إلى معايرة.',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 16)),
                    SizedBox(height: 8),
                    Text('يمكنك استخدام زاوية القبلة المعروضة بالأعلى.',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)),
                  ]);
                }
                final rotation = (qiblaBearing - heading) * math.pi / 180;
                return Column(children: [
                  Container(width: 230, height: 230,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: gold, width: 2), color: panel),
                    child: Stack(alignment: Alignment.center, children: [
                      const Positioned(top: 12, child: Text('N', style: TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 18))),
                      Transform.rotate(angle: rotation,
                        child: const Icon(Icons.navigation, color: gold, size: 112)),
                    ])),
                  const SizedBox(height: 18),
                  Text('اتجه مع السهم نحو القبلة', style: const TextStyle(color: Colors.white70, fontSize: 16)),
                  Text('اتجاه الهاتف: ${heading.toStringAsFixed(0)}°',
                    style: const TextStyle(color: Colors.white38, fontSize: 13)),
                ]);
              },
            ),
          ]),
        ),
      ),
    ),
  );
}

class AlertSettingsPage extends StatefulWidget {
  final bool tenMinuteAlert, prayerAlert;
  final Future<void> Function(bool,bool) onChanged;
  final Future<void> Function() onVoiceChanged;
  const AlertSettingsPage({super.key,required this.tenMinuteAlert,required this.prayerAlert,required this.onChanged,required this.onVoiceChanged});
  @override State<AlertSettingsPage> createState()=>_AlertSettingsPageState();
}
class _AlertSettingsPageState extends State<AlertSettingsPage> {
  late bool before=widget.tenMinuteAlert;
  late bool atPrayer=widget.prayerAlert;
  String selectedAdhanVoice=adhanVoices.first;
  final AudioPlayer _adhanPreviewPlayer=AudioPlayer();
  bool _previewPlaying=false;
  double _adhanVolume=0.8;
  static String _adhanFileUrl(String file) => 'https://raw.githubusercontent.com/Kiwifu/adhan-mp3/main/${Uri.encodeComponent(file)}';
  static const Map<String,String> _adhanFiles = {
    'محمد صديق المنشاوي':'Mohamed_Siddiq_El-Minshawi_-_Egypt_1_(محمد_صديق_المنشاوي_-_مصر).mp3',
    'محمود خليل الحصري':'Mahmoud_Khalil_Al_Hussary_-_Cairo_(محمود_خليل_الحصري_-_القاهرة).mp3',
    'نصر الدين طوبار':'Nasreddine_Toubar_(نصر_الدين_طوبار).mp3',
    'مشاري راشد العفاسي':'Mishary_Rashid_Alafasy_1_-_Kuwait_(مشاري_راشد_العفاسي_-_الكويت).mp3',
    'ناصر القطامي':'Nasser_Al_Qatami_-_HQ_(ناصر_القطامي).mp3',
    'عبدالباسط عبدالصمد':'Abdulbasit_Abdusamad_1_-_Egypt_(عبد_الباسط_عبد_الصمد_-_مصر).mp3',
  };
  @override void initState(){super.initState();_loadAdhanVoice();}
  Future<void> _loadAdhanVoice() async {
    final p=await SharedPreferences.getInstance();
    final saved=p.getString('selectedAdhanVoice');
    final savedVolume=p.getDouble('adhanVolume')??0.8;
    if(mounted){setState((){if(saved!=null&&adhanVoices.contains(saved))selectedAdhanVoice=saved;_adhanVolume=savedVolume.clamp(0.0,1.0);});}
    await _adhanPreviewPlayer.setVolume(_adhanVolume);
  }
  Future<void> _setAdhanVolume(double value) async {
    setState(()=>_adhanVolume=value);
    await _adhanPreviewPlayer.setVolume(value);
    final p=await SharedPreferences.getInstance();
    await p.setDouble('adhanVolume',value);
  }
  Future<void> _saveAdhanVoice(String voice) async {
    setState(()=>selectedAdhanVoice=voice);
    final p=await SharedPreferences.getInstance();
    await p.setString('selectedAdhanVoice',voice);
    await widget.onVoiceChanged();
  }
  @override void dispose(){_adhanPreviewPlayer.dispose();super.dispose();}
  Future<void> _togglePreview() async {
    try {
      if(_previewPlaying){
        await _adhanPreviewPlayer.stop();
        if(mounted)setState(()=>_previewPlaying=false);
        return;
      }
      final file=_adhanFiles[selectedAdhanVoice];
      if(file==null){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('لم نعثر بعد على تسجيل أذان موثوق لهذا القارئ.')));
        return;
      }
      await _adhanPreviewPlayer.setVolume(_adhanVolume);
      await _adhanPreviewPlayer.play(UrlSource(_adhanFileUrl(file)));
      if(mounted)setState(()=>_previewPlaying=true);
    } catch (_) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر تشغيل أذان هذا القارئ. تحقق من اتصال الإنترنت.')));
    }
  }
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:ui.TextDirection.rtl,
    child:Scaffold(appBar:AppBar(title:const Text('إعدادات التنبيهات',style:TextStyle(color:gold))),
      body:ListView(padding:const EdgeInsets.all(18),children:[
        const Text('صوت الأذان المفضل',style:TextStyle(color:gold,fontSize:16,fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(value:selectedAdhanVoice,decoration:const InputDecoration(border:OutlineInputBorder(),contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:8)),dropdownColor:panel,items:adhanVoices.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v){if(v!=null)_saveAdhanVoice(v);}),
        const SizedBox(height:8),
        Row(children:[const Expanded(child:Text('مستوى صوت الأذان المستقل',style:TextStyle(color:gold,fontWeight:FontWeight.bold))),Text('${(_adhanVolume*100).round()}%',style:const TextStyle(color:gold,fontWeight:FontWeight.bold))]),
        Slider(value:_adhanVolume,min:0,max:1,divisions:20,activeColor:gold,inactiveColor:Colors.white24,label:'${(_adhanVolume*100).round()}%',onChanged:_setAdhanVolume),
        const Text('هذا المستوى يُحفظ داخل التطبيق ويضبط صوت المعاينة. تشغيل الأذان المجدول بمستوى مستقل يحتاج استكمال مشغّل الخلفية؛ مستوى إشعار أندرويد الحالي لا يمكن تغييره من هذا الشريط.',style:TextStyle(color:Colors.orangeAccent,fontSize:11)),
        const SizedBox(height:8),
        const Text('معاينة تسجيل الأذان الخاص بالقارئ المختار. يتطلب التشغيل اتصالًا بالإنترنت؛ صوت سعد الغامدي لم يتوفر له ملف موثوق في المصدر الحالي.',style:TextStyle(color:Colors.white54,fontSize:12)),
        const SizedBox(height:8),
        FilledButton.icon(onPressed:_togglePreview,style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg),icon:Icon(_previewPlaying?Icons.stop:Icons.play_arrow),label:Text(_previewPlaying?'إيقاف معاينة الأذان':'استمع إلى معاينة الأذان')),
        const Divider(color:Colors.white12),
        SwitchListTile(value:before,activeColor:gold,title:const Text('تنبيه قبل الأذان بـ10 دقائق'),
          subtitle:const Text('إشعار قبل موعد كل صلاة'),
          onChanged:(v)async{setState(()=>before=v);await widget.onChanged(before,atPrayer);}),
        const Divider(color:Colors.white12),
        SwitchListTile(value:atPrayer,activeColor:gold,title:const Text('تنبيه عند دخول وقت الصلاة'),
          subtitle:const Text('إشعار مرتفع الأولوية وقد يظهر فوق التطبيقات وعلى شاشة القفل حسب أذونات أندرويد'),
          onChanged:(v)async{setState(()=>atPrayer=v);await widget.onChanged(before,atPrayer);}),
        const SizedBox(height:18),
        FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg),
          onPressed:()async{
            final a=prayerNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
            await a?.requestNotificationsPermission();
            await a?.requestExactAlarmsPermission();
            await widget.onChanged(before,atPrayer);
          },icon:const Icon(Icons.notifications_active),label:const Text('السماح بالتنبيهات الدقيقة')),
        const SizedBox(height:12),
        const Text('الأذان عند دخول الوقت يستخدم ملفًا صوتيًا مدمجًا داخل التطبيق عبر قناة تنبيه مستقلة. قد تحتاج لتفعيل صوت قناة «الأذان الكامل» من إعدادات إشعارات التطبيق؛ ويظل ظهور التنبيه متأثرًا بإعدادات الهاتف ووضع عدم الإزعاج.',
          style:TextStyle(color:Colors.white54,fontSize:12)),
      ])));
}
