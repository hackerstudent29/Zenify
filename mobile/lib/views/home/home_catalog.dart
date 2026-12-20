import '../../services/apple_editorial_service.dart';

/// Fixed artwork and catalogue identifiers. Song lists resolve on tap.
const homeShelves = <String, List<String>>{
  'Alternative': [
    'newinalternative',
    'newinindie',
    'heapsindie',
    'antidote',
    'pissinthewind',
    'ultrasound',
    'xs',
    's16',
    'darkroom',
  ],
  'Pop': [
    'biebsandchill',
    'globalpop',
    'newinpop',
    'viralpop',
    'raredeluxe',
    'moonmusic',
    '1984',
    'afterhours',
  ],
  '2010s': [
    'thanioruvan',
    'anirudhravichanderlovesongs',
    '2010stamilessentials',
  ],
  'Dance': ['newindance', 'breakingdance', 'futuredancehits'],
  'Telugu Music': [
    'telugudance',
    'teluguhits',
    'viraltelugu',
    'teluguessentials',
    'teluguromance',
  ],
  'Malayalam Music': ['viralmalayalam', 'malayalamhits', 'breakingmalayalam'],
  'Tamil Music': [
    'scene',
    'tamildeepavaliparty',
    'tamilrewind',
    'ultimatetamil',
    'tamilchill',
  ],
  'Regional Indian': [
    'tamilworkout',
    'tamildance',
    'udhungadasangubassboosted',
    'fafafa',
    'mounaalalo',
  ],
};
const homeMotion = <String>{
  'afterhours',
  'anirudhravichanderlovesongs',
  'breakingdance',
  'heapsindie',
  'malayalamhits',
  'moonmusic',
  'newinalternative',
  'newindance',
  'newinindie',
  'newinpop',
  'pissinthewind',
  'tamildance',
  'tamilworkout',
  'ultimatetamil',
  'ultrasound',
  'viralmalayalam',
  'viralpop',
};
const homeCollections = <String, AppleEditorialItem>{
  'heapsindie': AppleEditorialItem(
    id: 'pl.2b426ec1994e4120910214dab840c927',
    kind: AppleEditorialKind.playlist,
    title: "Heaps Indie",
    subtitle: "Zenify Music Alternative",
    appleUrl:
        'https://music.apple.com/in/playlist/heaps-indie/pl.2b426ec1994e4120910214dab840c927',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/55/02/f3/5502f3c8-85d0-44e5-29c9-ee660b8828b2/42d866f0-80ea-4e90-8984-acc6eb0054fa.png/592x592sr.webp',
  ),
  'antidote': AppleEditorialItem(
    id: 'pl.2e5ee4612fd246529e9e34d23549dc98',
    kind: AppleEditorialKind.playlist,
    title: "Antidote",
    subtitle: "Zenify Music Alternative",
    appleUrl:
        'https://music.apple.com/in/playlist/antidote/pl.2e5ee4612fd246529e9e34d23549dc98',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/64/06/74/64067457-8c80-c07f-8bb9-b65ad0113dbe/e50ad939-6c14-401d-885c-2e1ed6e0d739.png/592x592sr.webp',
  ),
  'viralpop': AppleEditorialItem(
    id: 'pl.fd06425fad934dcf9ac0fde49fd0a425',
    kind: AppleEditorialKind.playlist,
    title: "Viral Pop",
    subtitle: "Zenify Music",
    appleUrl:
        'https://music.apple.com/us/playlist/viral-pop/pl.fd06425fad934dcf9ac0fde49fd0a425',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/53/a2/10/53a210c4-6d16-17ef-5b4d-edd5a1aada60/79040ab5-b461-41d3-8b14-9990da9487cc.png/592x592sr.webp',
  ),
  'mounaalalo': AppleEditorialItem(
    id: '6846041616',
    kind: AppleEditorialKind.album,
    title: "Mounaalalo - Single",
    subtitle: "Siri Xander, Arra Aria Khayal & Kittu Vissapragada",
    appleUrl: 'https://music.apple.com/us/album/mounaalalo-single/6846041616',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/01/c1/54/01c15428-efd7-1baa-9dec-607c35e7e7ec/196875093008.jpg/592x592sr.webp',
  ),
  'udhungadasangubassboosted': AppleEditorialItem(
    id: '6844029079',
    kind: AppleEditorialKind.album,
    title: "Udhungada Sangu (Bass Boosted) - Single",
    subtitle: "Anirudh Ravichander & Dhanush",
    appleUrl:
        'https://music.apple.com/us/album/udhungada-sangu-bass-boosted-single/6844029079',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/63/08/4d/63084d84-675b-40bf-8536-d8b342881298/1200220604500.jpg/592x592sr.webp',
  ),
  'newinalternative': AppleEditorialItem(
    id: 'pl.132b9a231cbf464086b4f838b2726f94',
    kind: AppleEditorialKind.playlist,
    title: "New in Alternative",
    subtitle: "Zenify Music Alternative",
    appleUrl:
        'https://music.apple.com/in/playlist/new-in-alternative/pl.132b9a231cbf464086b4f838b2726f94',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/2e/81/d4/2e81d4e0-0f17-c1c8-d6fd-f61f6815454d/U0MtTVMtV1ctTmV3X0luX0FsdGVybmF0aXZlLUFEQU1fSUQ9OTkxNDAwNzI3LnBuZw.png/592x592sr.webp',
  ),
  'newinpop': AppleEditorialItem(
    id: 'pl.16ef2c958d6e4b20ac75d783cb787053',
    kind: AppleEditorialKind.playlist,
    title: "New in Pop",
    subtitle: "Zenify Music Pop",
    appleUrl:
        'https://music.apple.com/in/playlist/new-in-pop/pl.16ef2c958d6e4b20ac75d783cb787053',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/41/ab/b1/41abb1b2-3993-c9de-ca62-5323e25155b0/U0MtTVMtV1ctTmV3X0luX1BvcC1BREFNX0lEPTE0NjkyNjU1NTcucG5n.png/592x592sr.webp',
  ),
  'ultimatetamil': AppleEditorialItem(
    id: 'pl.ec9bdafa57a0453c954a87f6ebff2c17',
    kind: AppleEditorialKind.playlist,
    title: "Ultimate Tamil",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/in/playlist/ultimate-tamil/pl.ec9bdafa57a0453c954a87f6ebff2c17',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/28/cc/cc/28ccccb3-564c-1b5f-f4c4-ba2e09d76541/U0NfTVNfV1dfVWx0aW1hdGUtVGFtaWwtTm9Mb2dvLnBuZw.png/592x592sr.webp',
  ),
  'tamilworkout': AppleEditorialItem(
    id: 'pl.21bb36fa780844f4868b8a95b21a062a',
    kind: AppleEditorialKind.playlist,
    title: "Tamil Workout",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/in/playlist/tamil-workout/pl.21bb36fa780844f4868b8a95b21a062a',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/ac/55/b4/ac55b478-6175-bbb5-74a4-43178f1fa05c/592c71e4-c6f2-4cae-8350-0acbf9731e37.png/592x592sr.webp',
  ),
  'tamildance': AppleEditorialItem(
    id: 'pl.ccb9971c508346e395190031891192da',
    kind: AppleEditorialKind.playlist,
    title: "Tamil Dance",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/in/playlist/tamil-dance/pl.ccb9971c508346e395190031891192da',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/16/68/e9/1668e91d-f520-0bcb-2455-bec6b3b865fa/4621912c-a30b-4291-8190-a4a77500b824.png/592x592sr.webp',
  ),
  'globalpop': AppleEditorialItem(
    id: 'pl.fc93c98d0aea4e24a982d6b059a07506',
    kind: AppleEditorialKind.playlist,
    title: "Global Pop",
    subtitle: "Zenify Music Pop",
    appleUrl:
        'https://music.apple.com/in/playlist/global-pop/pl.fc93c98d0aea4e24a982d6b059a07506',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/6e/0f/51/6e0f5128-21c8-ddf3-fb5d-4574a041567f/U0MtTVMtV1ctR2xvYmFsX1BvcC1BREFNX0lEPTEwNzM3NzYyOTAucG5n.png/592x592sr.webp',
  ),
  'newindance': AppleEditorialItem(
    id: 'pl.9bd9accafe864654aac9f2dcceca5a69',
    kind: AppleEditorialKind.playlist,
    title: "New in Dance",
    subtitle: "Zenify Music Dance",
    appleUrl:
        'https://music.apple.com/in/playlist/new-in-dance/pl.9bd9accafe864654aac9f2dcceca5a69',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/f7/c4/b2/f7c4b293-86c3-67ed-6fd0-50a2b4ed034c/U0MtTVMtV1ctTmV3X0luX0RhbmNlLUFEQU1fSUQ9MTQ2NjEyMzY3MC5wbmc.png/592x592sr.webp',
  ),
  'breakingdance': AppleEditorialItem(
    id: 'pl.77a913605bba4a968c5cb2b93d87b2ca',
    kind: AppleEditorialKind.playlist,
    title: "Breaking Dance",
    subtitle: "Zenify Music Dance",
    appleUrl:
        'https://music.apple.com/in/playlist/breaking-dance/pl.77a913605bba4a968c5cb2b93d87b2ca',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/ed/fa/e2/edfae28c-4668-19b0-bb24-242ad3c094d2/U0MtTVMtV1ctQnJlYWtpbmdfRGFuY2VfRURNLUFEQU1fSUQ9MTEyNDU0MTA4My5wbmc.png/592x592sr.webp',
  ),
  'newinindie': AppleEditorialItem(
    id: 'pl.dbc3a7bd6b4843cb830af1b7cbbadbd6',
    kind: AppleEditorialKind.playlist,
    title: "New in Indie",
    subtitle: "Zenify Music Indie",
    appleUrl:
        'https://music.apple.com/in/playlist/new-in-indie/pl.dbc3a7bd6b4843cb830af1b7cbbadbd6',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/11/6a/79/116a79a3-eba6-048c-42e5-860ede25dbc9/U0MtTVMtTmV3X0luX0luZGllLUFEQU1fSUQ9MTUwOTU4MjkwMi5wbmc.png/592x592sr.webp',
  ),
  '1984': AppleEditorialItem(
    id: '1525580375',
    kind: AppleEditorialKind.album,
    title: "1984",
    subtitle: "GASHI",
    appleUrl: 'https://music.apple.com/us/album/1984/1525580375',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music114/v4/ea/07/3c/ea073c9e-8069-4fe9-4dc7-617c3571b400/886448678861.jpg/592x592sr.webp',
  ),
  'fafafa': AppleEditorialItem(
    id: '6832237869',
    kind: AppleEditorialKind.album,
    title: "FA FA FA (From \"O.M: Operation Mole\") - Single",
    subtitle: "Sai Abhyankkar & Thamizh Aadhavan",
    appleUrl:
        'https://music.apple.com/us/album/fa-fa-fa-from-o-m-operation-mole-single/6832237869',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/f0/d3/90/f0d390bf-d444-902c-90c0-2d4c3c8aa391/1200220458684.jpg/592x592sr.webp',
  ),
  'biebsandchill': AppleEditorialItem(
    id: '1504923655',
    kind: AppleEditorialKind.album,
    title: "Biebs and Chill - EP",
    subtitle: "Justin Bieber",
    appleUrl: 'https://music.apple.com/us/album/biebs-and-chill-ep/1504923655',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music123/v4/09/b1/16/09b116af-89c8-667b-f3d3-7b7a5c1125fa/20UMGIM23708.rgb.jpg/592x592sr.webp',
  ),
  'pissinthewind': AppleEditorialItem(
    id: '1876695013',
    kind: AppleEditorialKind.album,
    title: "Piss In The Wind",
    subtitle: "Joji",
    appleUrl: 'https://music.apple.com/us/album/piss-in-the-wind/1876695013',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/9b/04/4a/9b044a8b-4aea-cc21-d346-aba449a84380/823375006121_Cover.jpg/592x592sr.webp',
  ),
  'darkroom': AppleEditorialItem(
    id: '1726615516',
    kind: AppleEditorialKind.album,
    title: "Darkroom",
    subtitle: "Ghostly Kisses",
    appleUrl: 'https://music.apple.com/us/album/darkroom/1726615516',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/38/de/1c/38de1c4c-ac3a-5421-d977-c011bfa31d33/197190918076.jpg/592x592sr.webp',
  ),
  'raredeluxe': AppleEditorialItem(
    id: '1506655345',
    kind: AppleEditorialKind.album,
    title: "Rare (Deluxe)",
    subtitle: "Selena Gomez",
    appleUrl: 'https://music.apple.com/us/album/rare-deluxe/1506655345',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music115/v4/43/f5/ae/43f5aed4-6086-9e1b-0870-aa02b3da7a64/20UMGIM14807.rgb.jpg/592x592sr.webp',
  ),
  'moonmusic': AppleEditorialItem(
    id: '1751728791',
    kind: AppleEditorialKind.album,
    title: "Moon Music",
    subtitle: "Coldplay",
    appleUrl: 'https://music.apple.com/us/album/moon-music/1751728791',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/af/3c/0f/af3c0fe2-1c4f-8499-67a8-14a8e41fdbf8/5021732410535.jpg/592x592sr.webp',
  ),
  'afterhours': AppleEditorialItem(
    id: '1499385848',
    kind: AppleEditorialKind.album,
    title: "After Hours",
    subtitle: "The Weeknd",
    appleUrl: 'https://music.apple.com/us/album/after-hours/1499385848',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music125/v4/2b/b9/fe/2bb9fef5-d7f3-8345-25a9-db0e79fde4e4/20UMGIM11048.rgb.jpg/592x592sr.webp',
  ),
  'xs': AppleEditorialItem(
    id: '1783182368',
    kind: AppleEditorialKind.album,
    title: "X’s",
    subtitle: "Cigarettes After Sex",
    appleUrl: 'https://music.apple.com/us/album/xs/1783182368',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/dc/4d/3b/dc4d3b02-724e-86a8-5e70-53c52620a3a9/0720841303503_Cover.jpg/592x592sr.webp',
  ),
  's16': AppleEditorialItem(
    id: '1528773462',
    kind: AppleEditorialKind.album,
    title: "S16",
    subtitle: "Woodkid",
    appleUrl: 'https://music.apple.com/us/album/s16/1528773462',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music114/v4/c1/f1/bb/c1f1bb97-bb2d-a654-d52b-6427f0a475c8/20UMGIM26997.rgb.jpg/592x592sr.webp',
  ),
  'ultrasound': AppleEditorialItem(
    id: '1846655980',
    kind: AppleEditorialKind.album,
    title: "(((((ultraSOUND)))))",
    subtitle: "The Neighbourhood",
    appleUrl: 'https://music.apple.com/us/album/ultrasound/1846655980',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/04/6c/9b/046c9b90-ff04-7950-6e76-c5a63b646c30/093624826361.jpg/592x592sr.webp',
  ),
  'thanioruvan': AppleEditorialItem(
    id: '1019452820',
    kind: AppleEditorialKind.album,
    title: "Thani Oruvan (Original Motion Picture Soundtrack)",
    subtitle: "Hiphop Tamizha",
    appleUrl:
        'https://music.apple.com/in/album/kannala-kannala-the-melting-point-of-love/1019452820',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music115/v4/15/7c/42/157c42bd-751c-f0e8-270c-832cb6a0c8fc/886445395181.jpg/592x592sr.webp',
  ),
  'tamildeepavaliparty': AppleEditorialItem(
    id: 'pl.a5d5504b049c43c3a3121e87941767b0',
    kind: AppleEditorialKind.playlist,
    title: "Tamil Deepavali Party",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/in/playlist/tamil-deepavali-party/pl.a5d5504b049c43c3a3121e87941767b0',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/6c/c9/de/6cc9de24-cead-1e37-0e8b-a593e05959da/69520a1e-54ec-4d63-bffb-52163c09d19c.png/592x592sr.webp',
  ),
  'viralmalayalam': AppleEditorialItem(
    id: 'pl.f729e325a7f94e2a99a6e1adfec6f3a2',
    kind: AppleEditorialKind.playlist,
    title: "Viral Malayalam",
    subtitle: "Zenify Music Malayalam",
    appleUrl:
        'https://music.apple.com/in/playlist/viral-malayalam/pl.f729e325a7f94e2a99a6e1adfec6f3a2',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/9f/f1/c3/9ff1c34d-de75-8a8d-a6ea-517aacac5c29/3a4f22e1-e5b2-495b-b063-c5abb00a21c6.png/592x592sr.webp',
  ),
  'malayalamhits': AppleEditorialItem(
    id: 'pl.60dd84ecb1e14bf4b4ac9994fb18882f',
    kind: AppleEditorialKind.playlist,
    title: "Malayalam Hits",
    subtitle: "Zenify Music Malayalam",
    appleUrl:
        'https://music.apple.com/us/playlist/malayalam-hits/pl.60dd84ecb1e14bf4b4ac9994fb18882f',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/7c/07/e7/7c07e788-a08f-3464-17ff-f800d973d5b8/U0MtTVMtV1ctTWFsYXlhbGFtX0hpdHMtQURBTV9JRD0xMTM4OTY2OTIxLnBuZw.png/592x592sr.webp',
  ),
  'anirudhravichanderlovesongs': AppleEditorialItem(
    id: 'pl.80a297d19f9f489393390212a362dbd0',
    kind: AppleEditorialKind.playlist,
    title: "Anirudh Ravichander: Love Songs",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/us/playlist/anirudh-ravichander-love-songs/pl.80a297d19f9f489393390212a362dbd0',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features221/v4/85/84/dd/8584ddc7-a699-bb7d-027a-d3132ffb9582/mza_7960699454837846773.png/592x592sr.webp',
  ),
  '2010stamilessentials': AppleEditorialItem(
    id: 'pl.e0da7ca9d8774f1ca6461d66a3c01f55',
    kind: AppleEditorialKind.playlist,
    title: "2010s Tamil Essentials",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/in/playlist/2010s-tamil-essentials/pl.e0da7ca9d8774f1ca6461d66a3c01f55',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features116/v4/e7/9a/c5/e79ac52c-9061-3e4a-de1e-46cb6cbdad32/635947e6-89e2-4036-9e79-5effc76ea053.png/592x592sr.webp',
  ),
  'scene': AppleEditorialItem(
    id: '6831048832',
    kind: AppleEditorialKind.album,
    title: "Scene (Original Motion Picture Soundtrack)",
    subtitle: "Sushin Shyam",
    appleUrl:
        'https://music.apple.com/in/album/scene-original-motion-picture-soundtrack/6831048832',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/00/1b/aa/001baa17-a536-88d8-4701-75f59672415f/196874970492.jpg/592x592sr.webp',
  ),
  'tamilchill': AppleEditorialItem(
    id: 'pl.6c7ef4e6a1f2448fae7dd721314b91d2',
    kind: AppleEditorialKind.playlist,
    title: "Tamil Chill",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/in/playlist/tamil-chill/pl.6c7ef4e6a1f2448fae7dd721314b91d2',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/e6/61/e8/e661e851-c94c-9ba9-d9ea-9478ea4b2f82/4b9d470f-2242-4d42-ba93-91ff32af80be.png/592x592sr.webp',
  ),
  'tamilrewind': AppleEditorialItem(
    id: 'pl.b0e7de58e1ad40d3b2d1aaeafb97a722',
    kind: AppleEditorialKind.playlist,
    title: "Tamil Rewind",
    subtitle: "Zenify Music Tamil",
    appleUrl:
        'https://music.apple.com/in/playlist/tamil-rewind/pl.b0e7de58e1ad40d3b2d1aaeafb97a722',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/c3/28/7c/c3287c69-bb36-cfbf-7ae6-e752425008d9/76033ac1-3812-4884-9eab-4c94c3563bdb.png/592x592sr.webp',
  ),
  'teluguhits': AppleEditorialItem(
    id: 'pl.1be89625ddd94a80a1dff804b41efd63',
    kind: AppleEditorialKind.playlist,
    title: "Telugu Hits",
    subtitle: "Zenify Music Telugu",
    appleUrl:
        'https://music.apple.com/in/playlist/telugu-hits/pl.1be89625ddd94a80a1dff804b41efd63',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/fb/c2/da/fbc2da42-6208-0c3d-5946-f42d615d67ec/U0MtTVMtV1ctVGVsdWd1X0hpdHMtQURBTV9JRD0xMDEwNTgzNDczLnBuZw.png/592x592sr.webp',
  ),
  'teluguromance': AppleEditorialItem(
    id: 'pl.309ff6f19ad74c638af2d8d7caa3b464',
    kind: AppleEditorialKind.playlist,
    title: "Telugu Romance",
    subtitle: "Zenify Music Telugu",
    appleUrl:
        'https://music.apple.com/in/playlist/telugu-romance/pl.309ff6f19ad74c638af2d8d7caa3b464',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features113/v4/c2/d2/e2/c2d2e2f8-19dc-f621-f1e4-f9534ceeee8c/8573aca9-3fe7-43a1-8505-546ef8544477.png/592x592sr.webp',
  ),
  'telugudance': AppleEditorialItem(
    id: 'pl.6f07c6756f3247c38ce7a823bd5d1b82',
    kind: AppleEditorialKind.playlist,
    title: "Telugu Dance",
    subtitle: "Zenify Music Telugu",
    appleUrl:
        'https://music.apple.com/in/playlist/telugu-dance/pl.6f07c6756f3247c38ce7a823bd5d1b82',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/a2/ab/a6/a2aba6d4-d7be-9abd-63e2-f16dc9534d13/82a3adb9-66f3-477b-b03e-058bf9c9905f.png/592x592sr.webp',
  ),
  'teluguessentials': AppleEditorialItem(
    id: 'pl.697e71a7c59e4c2a8ff3365fe8496d30',
    kind: AppleEditorialKind.playlist,
    title: "Telugu Essentials",
    subtitle: "Zenify Music Telugu",
    appleUrl:
        'https://music.apple.com/in/playlist/telugu-essentials/pl.697e71a7c59e4c2a8ff3365fe8496d30',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/a3/c1/37/a3c1372b-f3ab-8c74-f190-b9f4dd3e3a1d/5396f0d9-1ba5-4dbe-8878-1d8441c39ca7.png/592x592sr.webp',
  ),
  'viraltelugu': AppleEditorialItem(
    id: 'pl.61e902b1764c4cb0b34f0a8ad55514f9',
    kind: AppleEditorialKind.playlist,
    title: "Viral Telugu",
    subtitle: "Zenify Music Telugu",
    appleUrl:
        'https://music.apple.com/in/playlist/viral-telugu/pl.61e902b1764c4cb0b34f0a8ad55514f9',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features/v4/ff/6f/e7/ff6fe7c6-9267-e41d-828a-4658836b2544/14cf103c-b197-4b0b-b352-7474ed4d9c6b.png/592x592sr.webp',
  ),
  'breakingmalayalam': AppleEditorialItem(
    id: 'pl.5011d91b3d9846fba536a004e91500b9',
    kind: AppleEditorialKind.playlist,
    title: "Breaking Malayalam",
    subtitle: "Zenify Music Malayalam",
    appleUrl:
        'https://music.apple.com/in/playlist/breaking-malayalam/pl.5011d91b3d9846fba536a004e91500b9',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/8b/53/f1/8b53f1ef-fb3a-94b5-8e60-9aa55b6a1a96/U0MtTVMtV1ctQnJlYWtpbmdfTWFsYXlhbGFtLUFEQU1fSUQ9MTEzODk2ODU1NC5wbmc.png/592x592sr.webp',
  ),
  'futuredancehits': AppleEditorialItem(
    id: 'pl.811ac0f053a242bbab06df4bebf90562',
    kind: AppleEditorialKind.playlist,
    title: "Future Dance Hits",
    subtitle: "Zenify Music Dance",
    appleUrl:
        'https://music.apple.com/in/playlist/future-dance-hits/pl.811ac0f053a242bbab06df4bebf90562',
    artworkUrl:
        'https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/fa/97/bc/fa97bc23-b9d5-2e69-cc8d-82415eec7ffc/U0MtTVMtV1ctRnV0dXJlX0RhbmNlX0hpdHMtQURBTV9JRD0xMDczNzc2Mjg2LnBuZw.png/592x592sr.webp',
  ),
};
