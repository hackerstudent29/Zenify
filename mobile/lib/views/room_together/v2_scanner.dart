import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../services/room_deep_links.dart';
import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
Future<String?> scanTogetherCode(BuildContext context)=>Navigator.push<String>(context,CupertinoPageRoute(builder:(_)=>const _Scanner()));
class _Scanner extends StatefulWidget{
 const _Scanner();
 @override State<_Scanner> createState()=>_ScannerState();
}
class _ScannerState extends State<_Scanner>{
 final scanner=MobileScannerController(formats:[BarcodeFormat.qrCode],detectionSpeed:DetectionSpeed.noDuplicates);
 bool done=false;
 @override void dispose(){scanner.dispose();super.dispose();}
 void scan(BarcodeCapture capture){
  if(done||!mounted)return;
  for(final b in capture.barcodes){
    final raw=b.rawValue?.trim();
    if(raw==null||raw.isEmpty)continue;
    final up=raw.toUpperCase();
    final uri=Uri.tryParse(raw);
    final hasCode=RegExp(r'^[A-Z0-9]{6}$').hasMatch(up);
    final hasRoomUri=uri!=null&&(parseRoomLink(uri)!=null||uri.pathSegments.any((s)=>RegExp(r'^[A-Z0-9]{6}$').hasMatch(s.toUpperCase()))||RegExp(r'^[A-Z0-9]{6}$').hasMatch((uri.queryParameters['code']??'').toUpperCase()));
    if(!hasCode&&!hasRoomUri)continue;
    done=true;
    scanner.stop();
    Navigator.pop(context,raw);
    return;
  }
 }
 @override Widget build(BuildContext context)=>Scaffold(backgroundColor:AT.bg,body:SafeArea(child:Column(children:[
 SheetHeader(title:'Scan Room QR',onClose:()=>Navigator.pop(context)),const Padding(padding:EdgeInsets.all(20),child:Text('Point at a Zenify invitation QR code',style:AT.subhead)),
 Expanded(child:Padding(padding:const EdgeInsets.all(20),child:ClipRRect(borderRadius:BorderRadius.circular(26),child:MobileScanner(controller:scanner,onDetect:scan)))),
 Padding(padding:const EdgeInsets.all(20),child:PillButton(label:'Enter code instead',expand:true,onTap:()=>Navigator.pop(context,''))),
 ])));
}
