// =============================================================================
// JavMenu plugin v1.0.6 — javmenu.com
// 1.0.5 (2026-11-25) closes L-T40. Root cause, convicted by the
// probe-4 device dump: the site serves localised templates whose
// card anchors carry a language-prefix segment — on the owner's
// iPhone the pages arrive in the English template, so every card
// href is https://javmenu.com/en/<CODE> instead of
// https://javmenu.com/<CODE>, and both the strict parser and the
// probe-era fallback (which required the code immediately after
// the host) matched zero cards; a list page landing on that
// template read as empty, which also stalled scroll pagination.
// 1.0.5 therefore: (1) accepts an optional two-letter language
// prefix in every javmenu.com URL pattern (list cards, detail
// canonical/URL code extraction, actress and genre anchors);
// (2) keeps the tolerant fallback parser as a permanent, silent
// second pass — all probe/debug machinery is removed, a genuine
// zero result returns an empty list again; (3) adds eight
// censored-genre rails to the home sections (owner selection).
// The /en/ template is reproducible from anywhere by fetching
// the /en/-prefixed URLs, which is what the release harness uses.
// 1.0.6 (2026-11-25) closes the completeness audit's gaps
// (completeness/AUDIT.md in the fix workspace): (G1) the site
// 302-clamps every listing at page 2,000 while its pager
// advertises up to 25,166 pages — jmPagination now caps the
// markup total at JM_MAX_PAGES so every list terminates at
// the true servable end, and totalItems is computed from the
// capped total (G8); (G2) every section's root catalogue is
// exposed as a '· Toàn bộ' category alongside its /online
// listing (all six roots verified live through the plugin:
// 23 items on page 1, roots diverge from /online at depth
// and their titles carry streams); (G3) genre coverage is
// now the site's full set — censored 288, western 214,
// uncensored 152, fc2 55 — harvested from the sections'
// /filter pages (chinese/hanime have no genre system).
// Built 2026-11-25 from the measured source hunt
// (~/workspace/jtv-source-hunt-20261125/probe-A.md) as the replacement
// for the dying njav source.
//
// Measured facts this build rests on (all verified from the VM
// 2026-11-25, fixtures in ~/workspace/jtv-source-fix-20261125-new/fixtures):
//   - Site answers HTTP 200 with no bot challenge. Every catalogue
//     family has an /online sub-section whose titles are GUARANTEED
//     to carry a stream; the plugin browses ONLY those (the raw
//     catalogue sections are metadata-only for most entries):
//       censored/online 4,158 pages · chinese/online 1,589 ·
//       fc2/online 464 · uncensored/online 271 · western/online 216 ·
//       hanime/online 81 — 23 cards per page on every section.
//   - Pagination is a URL query parameter (?page=N), so the
//     requested page is always known to the plugin itself; see the
//     FL-489 stash note at _jmRequestedPage below.
//   - Detail pages carry their streams as STATIC HTML: one
//     <video data-m3u8> (the primary) plus a tab list
//     (<a data-source="primary"|"tab" data-m3u8="...">). Measured
//     2–7 unique m3u8 per title across 8 sampled titles. No embed
//     resolution, no JS, no sign-in. The primary chain was fetched
//     end-to-end: master playlist 200 -> variant playlist 200 ->
//     first .ts segment 200 (1,175,752 bytes), all bare.
//   - Search: GET /search?wd=<query>&page=N — works by code
//     (verified: wd=SSIS-466 returns SSIS-466 first, page 2 exists).
//   - Titles: the site stores ONE title per work and serves it
//     identically on the zh/ja/en variants (measured on DLDSS-118
//     and PRED-357 x 3 variants each): many works keep the Japanese
//     original, some carry a Chinese translation. No variant
//     recovers the other language, so the plugin takes og:title
//     as-is (with the site's duplicated leading code stripped).
//   - Posters ride rotating third-party hosts. FL-488 check
//     (2026-11-25): the dominant host fmtu.sl2025p.com and the other
//     live hosts (picc.sex8sex855.com, c0.jdbstatic.com,
//     666.9989641.xyz) all return 200 with the apps' synthesized
//     image-host-root Referer — the FL-488 trap does NOT apply.
//     One host, pic.sex8sex844.com, currently 404s every sampled
//     object in EVERY referer mode including bare — dead objects,
//     not a referer rejection; titles whose poster lives there
//     show the apps' placeholder, exactly as the site's own
//     onerror fallback does. See PREP.md.
// =============================================================================

function getManifest() {
    return JSON.stringify({
        "id": "javmenu",
        "name": "JavMenu",
        "version": "1.0.6",
        "baseUrl": "https://javmenu.com",
        "iconUrl": "https://javmenu.com/favicon.ico",
        "isEnabled": true,
        "isAdult": true,
        "type": "MOVIE",
        "layoutType": "HORIZONTAL"
    });
}

function getHomeSections() {
    return JSON.stringify([
        { slug: 'censored/online', title: 'Có Che — Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'uncensored/online', title: 'Không Che — Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'fc2/online', title: 'FC2 — Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'chinese/online', title: 'Trung Quốc — Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'western/online', title: 'Âu Mỹ — Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'hanime/online', title: 'H-Anime — Mới Nhất', type: 'Grid', path: '' },
        { slug: 'censored/genre/17', title: 'Thể loại · 巨乳', type: 'Horizontal', path: '' },
        { slug: 'censored/genre/18', title: 'Thể loại · 中出', type: 'Horizontal', path: '' },
        { slug: 'censored/genre/20', title: 'Thể loại · 已婚婦女', type: 'Horizontal', path: '' },
        { slug: 'censored/genre/14', title: 'Thể loại · 乳交', type: 'Horizontal', path: '' },
        { slug: 'censored/genre/36', title: 'Thể loại · 淫語', type: 'Horizontal', path: '' },
        { slug: 'censored/genre/48', title: 'Thể loại · 蕩婦', type: 'Horizontal', path: '' },
        { slug: 'censored/genre/54', title: 'Thể loại · 亂倫', type: 'Horizontal', path: '' },
        { slug: 'censored/genre/57', title: 'Thể loại · 屁股', type: 'Horizontal', path: '' }
    ]);
}

// Genre lists harvested 2026-11-25 from the sections' /filter
// pages (static <span genre-id> elements; completeness audit
// section 4) — the site's full genre set in site order:
// censored 288, western 214, uncensored 152, fc2 55 (chinese
// and hanime have no genre system). Names are the site's own
// labels. Listings paginate at /<section>/genre/<id> through
// the generic list path, exactly like the original 25.
var JM_CENSORED_GENRES = [
    ['1570', 'LTX破解'], ['2', '其他戀物癖'], ['7', '處女'], ['13', '性愛'],
    ['23', '淫亂，真實'], ['33', '學校作品'], ['34', '妄想'], ['51', '出軌'],
    ['52', '強姦'], ['54', '亂倫'], ['56', '溫泉'], ['63', 'M男'],
    ['64', '女同性戀'], ['75', '跳舞'], ['86', '企畫'], ['103', '戀物癖'],
    ['107', '戀腿癖'], ['109', '戀乳癖'], ['111', '惡作劇'], ['112', '獵豔'],
    ['128', '運動'], ['130', '倒追'], ['132', '女同接吻'], ['135', '美容院'],
    ['145', '偷窺'], ['149', '奴隸'], ['157', '白天出軌'], ['160', '流汗'],
    ['162', '性騷擾'], ['165', '洗澡'], ['173', '情侶'], ['184', '爛醉如泥的'],
    ['185', '魔鬼系'], ['187', '處男'], ['196', '殘忍畫面'], ['200', '性感的'],
    ['206', '曬黑'], ['211', '雙性人'], ['218', '全裸'], ['221', '正太控'],
    ['234', '觸手'], ['243', '正常'], ['244', '奇異的'], ['249', '蠻橫嬌羞'],
    ['277', '男同性戀'], ['291', '韓國'], ['293', '偷窺'], ['300', '形象俱樂部'],
    ['305', '友誼'], ['316', '亞洲'], ['318', '暗黑系'], ['323', '天賦'],
    ['343', '被外國人幹'], ['344', '刺青紋身'], ['1544', '性轉換·女體化'], ['1547', '黑白配'],
    ['1555', '運動'], ['1557', '絕頂高潮'], ['1568', '純欲'], ['1', '高中女生'],
    ['5', '美少女'], ['6', '白人'], ['16', '婆婆'], ['20', '已婚婦女'],
    ['27', '藝人'], ['30', '女大學生'], ['32', '偶像'], ['44', '姐姐'],
    ['47', '各種職業'], ['48', '蕩婦'], ['55', '母親'], ['67', '女生'],
    ['70', '妓女'], ['82', '明星臉'], ['101', '新娘，年輕妻子'], ['105', '大小姐'],
    ['108', '秘書'], ['115', '護士'], ['118', '角色扮演者'], ['133', '賽車女郎'],
    ['136', '家教'], ['137', '黑人演員'], ['139', '妹妹'], ['140', '寡婦'],
    ['142', '女醫生'], ['144', '老闆娘，女主人'], ['153', '女主播'], ['158', '女教師'],
    ['163', '其他學生'], ['169', '模特兒'], ['172', '格鬥家'], ['188', '展場女孩'],
    ['190', '禮儀小姐'], ['201', '女檢察官'], ['204', '講師'], ['224', '服務生'],
    ['233', '伴侶'], ['237', '車掌小姐'], ['245', '女兒'], ['246', '年輕女孩'],
    ['264', '公主'], ['265', '童年朋友'], ['274', '飛特族'], ['282', '亞洲女演員'],
    ['341', '痴漢'], ['1553', '媽媽的朋友'], ['1567', '老年男性'], ['1569', '養女'],
    ['3', '眼鏡'], ['4', '制服外套'], ['43', '角色扮演'], ['49', '內衣'],
    ['58', '制服'], ['78', '水手服'], ['84', '泳裝'], ['89', '裸體圍裙'],
    ['95', '和服，喪服'], ['96', '女忍者'], ['99', '身體意識'], ['106', '連褲襪'],
    ['113', '女傭'], ['114', 'OL'], ['116', '貓耳女'], ['125', '內衣'],
    ['126', '學校泳裝'], ['127', '運動短褲'], ['129', '迷你裙'], ['143', '浴衣'],
    ['151', '女戰士'], ['154', '校服'], ['156', '猥褻穿著'], ['177', '緊身衣'],
    ['181', '娃娃'], ['182', '蘿莉角色扮演'], ['192', '女裝人妖'], ['198', '過膝襪'],
    ['199', '泡泡襪'], ['203', '空中小姐'], ['207', '旗袍'], ['216', '兔女郎'],
    ['223', '女祭司'], ['230', '動畫人物'], ['248', '迷你裙警察'], ['270', '修女'],
    ['297', 'COSPLAY服飾'], ['1541', '靴子'], ['1546', '高跟鞋'], ['15', '成熟的女人'],
    ['17', '巨乳'], ['19', '蘿莉塔'], ['22', '無毛'], ['57', '屁股'],
    ['62', '高'], ['65', '苗條'], ['91', '乳房'], ['92', '孕婦'],
    ['98', '巨大陰莖'], ['104', '胖女人'], ['131', '巨大屁股'], ['134', '瘦小身型'],
    ['146', '平胸'], ['147', '變性者'], ['166', '肌肉'], ['217', '超乳'],
    ['338', '素人'], ['339', '美腳'], ['1564', '多毛'], ['14', '乳交'],
    ['18', '中出'], ['24', '多P'], ['25', '69'], ['36', '淫語'],
    ['37', '女上位'], ['38', '自慰'], ['42', '放尿'], ['46', '顏射'],
    ['61', '足交'], ['68', '潮吹'], ['69', '按摩'], ['72', '口交'],
    ['73', '舔陰'], ['74', '肛交'], ['77', '手指插入'], ['81', '吞精'],
    ['100', '母乳'], ['102', '手淫'], ['110', '濫交'], ['123', '深喉'],
    ['124', '接吻'], ['141', '拳交'], ['195', '飲尿'], ['197', '騎乗位'],
    ['202', '排便'], ['209', '食糞'], ['340', '剃毛'], ['342', '二穴同時挿入'],
    ['1538', '兩男一女'], ['1539', '兩女一男'], ['1540', '兩男兩女'], ['1551', '打屁股'],
    ['1556', '瑜伽·健身'], ['1565', '後入'], ['1566', '不穿胸罩'], ['21', '凌辱'],
    ['29', '捆綁'], ['31', '緊縛'], ['39', '跳蛋'], ['41', '輪姦'],
    ['50', '玩具'], ['53', '監禁'], ['60', 'SM'], ['66', '戶外'],
    ['71', '乳液'], ['76', '按摩棒'], ['79', '羞恥'], ['90', '女優按摩棒'],
    ['93', '拘束'], ['94', '調教'], ['120', '插入異物'], ['138', '灌腸'],
    ['155', '藥物'], ['159', '露出'], ['170', '立即口交'], ['171', '汽車性愛'],
    ['176', '催眠'], ['179', '鴨嘴'], ['180', '糞便'], ['225', '脫衣'],
    ['232', '子宮頸'], ['315', '導尿'], ['346', '蒙面・面罩'], ['1533', '無碼破解'],
    ['1548', '假陽具'], ['1550', '鼻鉤'], ['8', '精選，綜合'], ['9', '國外進口'],
    ['10', '4小時以上作品'], ['11', '戲劇'], ['12', '成人電影'], ['26', '介紹影片'],
    ['45', '第一人稱攝影'], ['80', '首次亮相'], ['83', '薄馬賽克'], ['85', '數位馬賽克'],
    ['87', '投稿'], ['88', '業餘'], ['97', '紀錄片'], ['117', '去背影片'],
    ['121', '獨立製作'], ['148', '主觀視角'], ['150', '戰鬥行動'], ['152', '特效'],
    ['161', '16小時以上作品'], ['164', '故事集'], ['168', '局部特寫'], ['175', '經典'],
    ['178', '戀愛'], ['189', '重印版'], ['191', '歷史劇'], ['194', '寫真偶像'],
    ['212', 'VR'], ['213', '感謝祭'], ['227', '3D'], ['236', '給女性觀眾'],
    ['242', '訪問'], ['250', '教學'], ['253', '恐怖'], ['254', '西洋片'],
    ['266', '科幻'], ['267', '行動'], ['271', '綜合短篇'], ['273', '滑稽模仿'],
    ['280', '男性'], ['284', '冒險'], ['285', '模擬'], ['292', '愛好，文化'],
    ['296', '懸疑'], ['311', 'R-15'], ['312', '美少女電影'], ['314', '感官作品'],
    ['325', '觸摸打字'], ['330', '素人作品'], ['335', 'HDTV'], ['345', '無碼流出'],
    ['347', '4K'], ['1535', '原作改編'], ['1552', '單體作品'], ['1554', '共演']
];

var JM_WESTERN_GENRES = [
    ['1279', '情侶幻想'], ['1281', '婚禮'], ['1283', '汽車'], ['1293', '戀物癖'],
    ['1294', '微變態'], ['1295', 'SM'], ['1349', '派對'], ['1356', '芭蕾'],
    ['1360', '人體彩繪'], ['1366', '業餘'], ['1367', '聖誕'], ['1368', '萬聖節'],
    ['1369', '感恩節'], ['1370', '復活節'], ['1372', '瑜伽'], ['1380', '足球'],
    ['1381', '保姆'], ['1383', '桑拿'], ['1386', '軍事'], ['1387', '遊戲'],
    ['1398', '歐洲人'], ['1399', '俄國人'], ['1415', '按摩'], ['1430', '騙色'],
    ['1432', '按摩油'], ['1436', '女同性戀'], ['1437', '成熟妈妈'], ['1442', '綠帽男'],
    ['1444', '採訪'], ['1448', '跨種族'], ['1456', '亞洲人'], ['1458', '拉丁美女'],
    ['1462', '奇聞趣事'], ['1463', '運動健身'], ['1471', '第一人稱視角'], ['1481', '業餘'],
    ['1558', '紋身/穿孔'], ['1559', '歐洲人'], ['1560', '短髮'], ['1561', '臥室'],
    ['1563', '芭蕾'], ['1273', '褐髮'], ['1278', '修剪的陰毛'], ['1299', '紋身/穿孔'],
    ['1307', '巨乳'], ['1318', '金髮'], ['1382', '大號美女'], ['1384', '貧乳'],
    ['1388', '陰毛'], ['1392', '紅頭髮'], ['1400', '肌肉發達'], ['1401', '短髮'],
    ['1411', '大屁股'], ['1413', '黑髮'], ['1422', '藍色眼晴'], ['1426', '比基尼直線'],
    ['1429', '大陰莖'], ['1431', '黑人美女'], ['1440', '自然乳房'], ['1445', '小個子美女'],
    ['1447', '曬痕'], ['1457', '瘦女孩'], ['1459', '白虎'], ['1472', '豐滿'],
    ['1473', '曲線身材'], ['1475', '勻稱身材'], ['1476', '雪白皮膚'], ['1477', '曬黑皮膚'],
    ['1478', '小屁股'], ['1479', '翹臀'], ['1274', '俯臥後入式'], ['1285', '顏射'],
    ['1291', '足交'], ['1292', '小便'], ['1296', '69'], ['1297', '吞精'],
    ['1298', '精液交換'], ['1329', '射精'], ['1340', '側躺後入'], ['1350', '脫衣舞'],
    ['1351', '內射'], ['1353', '疊屁股'], ['1355', '換妻'], ['1362', '乳交'],
    ['1371', '拳交'], ['1375', '口塞器'], ['1378', '流汗'], ['1385', '3P'],
    ['1389', '前吞後入'], ['1390', '肛交'], ['1391', '雙插'], ['1393', '深喉'],
    ['1394', '兩男一女'], ['1395', '手淫'], ['1402', '潮吹'], ['1403', '打飛機'],
    ['1404', '站立背入式'], ['1406', '兩男兩女'], ['1407', '舔肛'], ['1408', '4P'],
    ['1409', '兩女一男'], ['1410', '顏面騎乘'], ['1412', '肛門擴張'], ['1414', '口交'],
    ['1416', '接吻'], ['1417', '打屁股'], ['1418', '群交'], ['1419', '肛交轉口交'],
    ['1420', '多男對一女'], ['1421', '肛門射精'], ['1423', '旁觀'], ['1427', '偷窺'],
    ['1428', '舔陰'], ['1433', '打樁式'], ['1439', '背入式'], ['1450', '騎乘位'],
    ['1452', '蕾絲剪刀式'], ['1453', '電動馬鞍'], ['1454', '緊縛'], ['1455', '玩具'],
    ['1460', '傳教剪刀式'], ['1461', '站立抽插'], ['1464', '粗暴性愛'], ['1467', '調教'],
    ['1470', '傳教士'], ['1275', '牛仔褲'], ['1276', '膠乳'], ['1277', '靴子'],
    ['1308', '緊身衣'], ['1312', '吊襪腰帶'], ['1327', '背心'], ['1328', '裙子'],
    ['1330', '短裙'], ['1331', '短褲'], ['1332', '綁腿'], ['1333', '太陽鏡'],
    ['1334', '帽子'], ['1335', '襯衫'], ['1343', '睡衣'], ['1345', '內褲'],
    ['1354', '牛仔短褲'], ['1405', '蕾絲'], ['1434', '高跟鞋'], ['1435', '絲襪'],
    ['1438', '吊帶'], ['1441', '比基尼'], ['1443', '眼鏡'], ['1451', '眼罩'],
    ['1466', '制服'], ['1480', '絲襪'], ['1280', '浴室'], ['1282', '海灘'],
    ['1284', '泳池'], ['1286', '辦公室'], ['1287', '車庫'], ['1288', '停車場'],
    ['1289', '船'], ['1302', '酒吧'], ['1303', '餐廳'], ['1338', '廚房'],
    ['1339', '室內'], ['1341', '浴缸'], ['1344', '酒店房間'], ['1346', '監獄'],
    ['1357', '更衣室'], ['1358', '醫院'], ['1359', '公園'], ['1364', '圖書館'],
    ['1365', '劇院'], ['1374', '尋歡洞'], ['1396', '臥室'], ['1397', '客廳'],
    ['1446', '戶外'], ['1465', '學校'], ['1290', '媽媽'], ['1300', '女抖S'],
    ['1301', '抖M'], ['1304', '妻子'], ['1305', '拉拉隊長'], ['1306', '廚師'],
    ['1309', '罪犯'], ['1310', '醫生'], ['1311', '消防隊員'], ['1313', '女童子軍'],
    ['1314', '救生員'], ['1315', '女傭'], ['1316', '維修工'], ['1317', '水管工'],
    ['1319', '警察'], ['1320', '囚犯'], ['1321', '水手'], ['1322', '女學生'],
    ['1323', '女戰士'], ['1324', '特務'], ['1325', '老師'], ['1326', '女服務員'],
    ['1336', '秘書'], ['1337', '女商人'], ['1347', '法官'], ['1348', '律師'],
    ['1361', '空姐'], ['1363', '老闆'], ['1376', '繼女'], ['1379', '角色扮演'],
    ['1424', '女友'], ['1425', '女神'], ['1449', '少女'], ['1468', '醫生/護士'],
    ['1469', '性愛專家'], ['1474', '熟女'], ['1342', '幕後花絮'], ['1352', '其他'],
    ['1373', '獨占'], ['1377', '粉絲作品']
];

var JM_UNCENSORED_GENRES = [
    ['503', '二穴同插'], ['514', '輪姦'], ['525', '女同性戀'], ['536', '無套內射'],
    ['541', '69'], ['542', '濫交'], ['543', '玩具'], ['544', '偷窺'],
    ['545', '旅行'], ['546', '捆綁'], ['547', '按摩'], ['548', '其他'],
    ['549', '口爆'], ['552', '尿失禁'], ['555', '戀物癖'], ['556', '乳液'],
    ['559', '與外國人玩'], ['560', '立即口交'], ['561', '1v1性交'], ['562', '淫蕩手淫'],
    ['563', '深喉'], ['564', '淋浴沐浴'], ['565', 'M字開腿'], ['566', '淫語'],
    ['567', '打手槍'], ['568', '足交'], ['569', '泡泡浴'], ['570', '跳舞'],
    ['571', '背後插入'], ['572', '搭訕'], ['573', '潮吹'], ['576', '妊娠'],
    ['577', '3P'], ['578', '迷你裙'], ['579', '性奴'], ['580', '首次亮相'],
    ['581', '左右口交'], ['582', '奧斯曼株式會社'], ['583', '女體料理'], ['584', '龜甲捆綁'],
    ['585', '顏射'], ['586', '站立性交'], ['587', '騎乘位'], ['588', '背部騎乘位'],
    ['589', '車站性交'], ['590', '乳交'], ['591', '粉紅'], ['592', '跳'],
    ['593', '口塞'], ['594', '輪姦'], ['595', '第一人稱視角(POV)'], ['596', '口爆/吞精'],
    ['597', '浪叫'], ['598', '肛交'], ['599', '戶外'], ['600', '露出'],
    ['601', '公共場所'], ['602', '出軌'], ['603', '亂倫'], ['604', '汽車性愛'],
    ['605', '電車痴漢'], ['606', '南國度假地'], ['607', '肛交'], ['608', '在他人面前'],
    ['611', '假陽具'], ['612', '顏面騎乘'], ['613', '立即騎乘'], ['614', '口交'],
    ['615', '腔鏡'], ['618', '束縛'], ['629', '顏射'], ['640', '中出'],
    ['1536', '母乳'], ['1542', '舔'], ['1562', '騎乘位'], ['553', '女學生'],
    ['554', '姐姐'], ['557', '女大學生'], ['574', '單純'], ['575', '幼妻'],
    ['609', 'M男'], ['610', '痴女與M男'], ['616', '巨乳爆乳'], ['617', '和服'],
    ['619', '熟女'], ['620', '美少女'], ['621', '美乳'], ['622', '痴女'],
    ['623', '白虎'], ['624', '美女'], ['625', '曬黑'], ['626', '苗條'],
    ['627', '貧乳'], ['628', '太太'], ['630', '捲髮'], ['631', '美腳'],
    ['632', '漂亮屁股'], ['633', '眼鏡娘'], ['634', '美穴'], ['635', '淫亂S女'],
    ['636', 'M女'], ['637', '人妻'], ['638', '素人'], ['639', '辣妹'],
    ['641', '精緻身材'], ['642', '混血美女'], ['643', '高挑身材'], ['644', '短髮'],
    ['645', '變性人'], ['646', '肉肉女'], ['504', '女傭'], ['505', '婚紗禮服'],
    ['506', '泳裝'], ['507', '女醫生'], ['508', '濕透'], ['509', '雪白皮膚'],
    ['510', '漁網褲襪'], ['511', '播音員'], ['512', '蘿莉'], ['513', '西方時'],
    ['515', '女主角'], ['516', '運動裝'], ['517', '女教師'], ['518', '比基尼'],
    ['519', '家庭教師'], ['520', '空姐'], ['521', '體育Cosplay'], ['550', '女子高生製服'],
    ['551', '學校泳裝'], ['558', '連褲襪'], ['647', '角色扮演'], ['648', '製服'],
    ['649', 'OL'], ['650', '護士'], ['1543', '高跟鞋'], ['522', '人氣標題'],
    ['523', '惡搞'], ['524', '戲劇'], ['526', '店長推薦'], ['527', '知名女優'],
    ['528', '最新影片'], ['529', '動漫'], ['530', '獨占影片'], ['531', '復古'],
    ['532', '金發'], ['533', '寫真'], ['534', '正在上映'], ['535', '懷舊'],
    ['537', '精品收藏'], ['538', 'DVD已售罄'], ['539', '週排名第一的作品'], ['540', '2018暢銷Top100']
];

var JM_FC2_GENRES = [
    ['1482', '私人攝影'], ['1483', '素人'], ['1484', '內射'], ['1485', '口交'],
    ['1486', '原作'], ['1487', '熟女'], ['1488', '苗條'], ['1489', '美女'],
    ['1490', '流出'], ['1491', '辦公室美女'], ['1492', '無碼'], ['1493', '美乳'],
    ['1494', '巨乳'], ['1495', '戀物癖'], ['1496', '無套性交'], ['1497', '吞精'],
    ['1498', 'SM'], ['1499', '露出'], ['1500', '手淫'], ['1501', '車內性愛'],
    ['1502', '角色扮演'], ['1503', '可愛'], ['1504', '按摩'], ['1505', '白虎'],
    ['1506', '高清'], ['1507', '人妻'], ['1508', '年輕'], ['1509', '女大學生'],
    ['1510', '內褲'], ['1511', '騎乘位'], ['1512', '美少女'], ['1513', '妻子出軌'],
    ['1514', '口內射精'], ['1515', '制服'], ['1516', '自拍'], ['1517', '其他'],
    ['1518', '視頻聊天'], ['1519', '電車'], ['1520', '模特兒'], ['1521', '女同'],
    ['1522', '偶像'], ['1523', '泳衣'], ['1524', '海外'], ['1525', '童顔'],
    ['1526', '男同'], ['1527', '3P'], ['1528', '家庭主婦'], ['1529', '日本動漫'],
    ['1530', '金發'], ['1531', '成人'], ['1532', '人母'], ['1534', '字幕'],
    ['1537', '母乳'], ['1545', '肛交'], ['1549', '曬黑']
];

// Genre exposure sets, in category order: censored first
// (the original mechanism), then the three sections 1.0.6 adds.
var JM_GENRE_SETS = [
    { section: 'censored', genres: JM_CENSORED_GENRES },
    { section: 'uncensored', genres: JM_UNCENSORED_GENRES },
    { section: 'western', genres: JM_WESTERN_GENRES },
    { section: 'fc2', genres: JM_FC2_GENRES }
];

function jmSectionCategories() {
    return [
        { name: 'Có che', slug: 'censored/online' },
        { name: 'Có che · Toàn bộ', slug: 'censored' },
        { name: 'Không che', slug: 'uncensored/online' },
        { name: 'Không che · Toàn bộ', slug: 'uncensored' },
        { name: 'FC2', slug: 'fc2/online' },
        { name: 'FC2 · Toàn bộ', slug: 'fc2' },
        { name: 'Trung Quốc', slug: 'chinese/online' },
        { name: 'Trung Quốc · Toàn bộ', slug: 'chinese' },
        { name: 'Âu Mỹ', slug: 'western/online' },
        { name: 'Âu Mỹ · Toàn bộ', slug: 'western' },
        { name: 'H-Anime', slug: 'hanime/online' },
        { name: 'H-Anime · Toàn bộ', slug: 'hanime' }
    ];
}

function getPrimaryCategories() {
    var cats = jmSectionCategories();
    JM_GENRE_SETS.forEach(function (set) {
        set.genres.forEach(function (g) {
            cats.push({ name: 'Thể loại · ' + g[1], slug: set.section + '/genre/' + g[0] });
        });
    });
    return JSON.stringify(cats);
}

function getFilterConfig() {
    var cats = jmSectionCategories().map(function (c) {
        return { name: c.name, value: c.slug };
    });
    JM_GENRE_SETS.forEach(function (set) {
        set.genres.forEach(function (g) {
            cats.push({ name: 'Thể loại · ' + g[1], value: set.section + '/genre/' + g[0] });
        });
    });
    return JSON.stringify({
        sort: [
            { name: 'Mới nhất', value: 'latest' },
            { name: 'Tải nhiều nhất', value: 'download' }
        ],
        category: cats
    });
}

// =============================================================================
// URL GENERATION
// =============================================================================

var JM = "https://javmenu.com";
var DESKTOP_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

// Requested-page stash for list/search pagination (L-T39/FL-489
// fix, following the hentaihub/missav precedent): getUrlList and
// getUrlSearch receive the requested page (filters.page);
// parseListResponse does not. The apps adopt the reported
// pagination.currentPage as their own page counter (CategoryView /
// TVBrowseView: page = result.pagination.currentPage after every
// fetch), so currentPage must be the page that was actually
// requested — never a value scraped from pagination markup. The
// engine serializes each JS call per plugin, but the
// getUrl* -> fetch -> parse cycle is not atomic (the fetch runs
// between engine calls); the pairing is reliable because every
// list/search flow in the apps is single-flight per surface (the
// views' isLoadingMore guards; home requests page 1 only; the
// actor merge paginates per plugin in lockstep), and this same
// stash pattern is device-proven in hentaihub; 0 = no stash (the
// markup scrape remains the fallback).
var _jmRequestedPage = 0;

function getUrlList(slug, filtersJson) {
    var filters = JSON.parse(filtersJson || "{}");
    var page = parseInt(filters.page) || 1;
    _jmRequestedPage = page;
    var path = filters.category ? filters.category : (slug || "censored/online");
    if (path.indexOf("/") === 0) path = path.substring(1);
    // Actor filmographies are listable too (measured: /actor/<id>
    // carries the same cards and paginates); their slug shape is
    // 'actor/<id>' and needs no special case beyond the generic
    // path handling here.
    var url = JM + "/" + path;
    // ?sort=download is the one verified sort (measured: it changes
    // the ordering on /censored/online); it rides before page=,
    // byte-shaped like the verified request.
    if (filters.sort && filters.sort !== "latest") {
        url += "?sort=" + encodeURIComponent(filters.sort) + "&page=" + page;
    } else {
        url += "?page=" + page;
    }
    return url;
}

function getUrlSearch(keyword, filtersJson) {
    var filters = JSON.parse(filtersJson || "{}");
    var page = parseInt(filters.page) || 1;
    _jmRequestedPage = page;
    return JM + "/search?wd=" + encodeURIComponent(keyword) + "&page=" + page;
}

function getUrlDetail(id) {
    if (!id) return "";
    if (id.indexOf("http") === 0) return id;
    if (id.indexOf("/") === 0) return JM + id;
    return JM + "/" + id;
}

function getUrlCategories() { return ""; } // No static genre index page (measured); categories are static above.
function getUrlCountries() { return ""; } // Not supported
function getUrlYears() { return ""; } // Not supported

// =============================================================================
// UTILS
// =============================================================================

var PluginUtils = {
    cleanText: function (text) {
        if (!text) return "";
        return text.replace(/<[^>]*>/g, "")
            .replace(/&amp;/g, "&")
            .replace(/&quot;/g, '"')
            .replace(/&#039;/g, "'")
            .replace(/&#39;/g, "'")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/\s+/g, " ")
            .trim();
    },
    decodeEntities: function (text) {
        if (!text) return "";
        return text.replace(/&amp;/g, "&")
            .replace(/&quot;/g, '"')
            .replace(/&#039;/g, "'")
            .replace(/&#39;/g, "'")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">");
    },
    absolutize: function (url, base) {
        if (!url) return "";
        url = PluginUtils.decodeEntities(url);
        if (url.indexOf("http") === 0) return url;
        if (url.indexOf("//") === 0) return "https:" + url;
        if (url.charAt(0) === "/") return base + url;
        return base + "/" + url;
    }
};

// The site's card title is "<CODE> <TITLE>"; strip the leading code
// (and, for og:title, the site's duplicated "<CODE> <CODE>" prefix).
function jmStripCode(title, code) {
    if (!title) return "";
    var t = title;
    if (code) {
        if (t.indexOf(code + " " + code + " ") === 0) t = t.substring(code.length * 2 + 2);
        else if (t.indexOf(code + " ") === 0) t = t.substring(code.length + 1);
        else if (t === code) t = "";
    }
    return t.trim();
}

// Largest ?page=N found in any href (the Bootstrap pager's
// last-page link carries the true total). &amp; is normalised
// first — search pages encode their pager hrefs that way
// (measured: search page 1 exposes NO raw ?page= links, yet
// page 2 exists). Returns 0 when no pager link exists.
function jmMarkupTotalPages(html) {
    var norm = html.replace(/&amp;/g, "&");
    var total = 0;
    var re = /href="[^"]*[?&]page=(\d+)/g, m;
    while ((m = re.exec(norm)) !== null) {
        var p = parseInt(m[1]);
        if (p > total) total = p;
    }
    return total;
}

// Fallback current-page signal (used only when no request stash
// exists): the Bootstrap active-page span.
function jmMarkupCurrentPage(html) {
    var m = html.match(/aria-current="page"[^>]*>\s*<span[^>]*>\s*(\d+)/i) ||
        html.match(/class="page-item active"[^>]*>[\s\S]{0,80}?<span class="page-link">\s*(\d+)/i);
    return m ? (parseInt(m[1]) || 0) : 0;
}

// =============================================================================
// LIST / SEARCH PARSER
// Cards (measured on every /online section, genre lists, actor
// pages and search results — one shared shape): an anchor to
// /<CODE> wrapping the poster <img class="card-img-top" data-src>,
// and a card-body anchor whose <p class="card-text" title="<CODE>
// <TITLE>"> repeats the title in text form. The img alt carries
// the same title as a fallback:
// "<CODE> - <CODE> <TITLE> - JAV目錄大全javmenu.com".
// =============================================================================

var JM_PAGE_SIZE = 23; // measured on every list type, 2026-11-25
var JM_MAX_PAGES = 2000; // server clamp: any listing page
// above this 302-redirects to page 2,000 while the pager
// advertises up to 25,166 (completeness audit section 2,
// measured on section, root and genre listings)

function jmParseCards(html) {
    // Pass 1: code -> title from the card-body anchors.
    var titles = {};
    var tRe = /href="https:\/\/javmenu\.com\/(?:[a-z]{2}\/)?([A-Za-z0-9][A-Za-z0-9-]*)"[^>]*>\s*<h5[^>]*>[\s\S]*?<p class="card-text[^"]*"[^>]*title="([^"]*)"/g;
    var tm;
    while ((tm = tRe.exec(html)) !== null) {
        if (!titles[tm[1]]) titles[tm[1]] = jmStripCode(PluginUtils.decodeEntities(tm[2]), tm[1]);
    }
    // Pass 2: the poster anchors, in document order.
    var items = [];
    var seen = {};
    var aRe = /<a href="https:\/\/javmenu\.com\/(?:[a-z]{2}\/)?([A-Za-z0-9][A-Za-z0-9-]*)">([\s\S]*?)<\/a>/g;
    var am;
    while ((am = aRe.exec(html)) !== null) {
        var code = am[1];
        var block = am[2];
        if (block.indexOf("card-img-top") === -1) continue;
        if (seen[code]) continue;
        var img = block.match(/<img[^>]+class="card-img-top[^"]*"[^>]*>/i);
        var poster = "";
        var alt = "";
        if (img) {
            var ds = img[0].match(/data-src="([^"]+)"/i);
            var sr = img[0].match(/\ssrc="([^"]+)"/i);
            if (ds) poster = ds[1];
            else if (sr && sr[1].indexOf("loading") === -1 && sr[1].indexOf("no_preview") === -1) poster = sr[1];
            var al = img[0].match(/alt="([^"]*)"/i);
            if (al) alt = PluginUtils.decodeEntities(al[1]);
        }
        var title = titles[code] || "";
        if (!title && alt) {
            var t = alt;
            if (t.indexOf(code + " - ") === 0) t = t.substring(code.length + 3);
            t = t.replace(/\s*-\s*JAV目錄大全javmenu\.com\s*$/, "");
            title = jmStripCode(t, code);
        }
        if (!title) title = code;
        seen[code] = true;
        items.push({
            id: code,
            title: title,
            posterUrl: PluginUtils.absolutize(poster, JM),
            backdropUrl: PluginUtils.absolutize(poster, JM),
            description: "",
            year: 0,
            quality: "HD",
            episode_current: "",
            lang: ""
        });
    }
    return items;
}

// Tolerant fallback extraction (permanent since 1.0.5, born as
// the L-T40 probe): called ONLY when the strict parser found
// zero cards. Tier 1 accepts the card anchor with the href
// anywhere in the tag, single or double quotes, http / https /
// protocol-relative, optional www. Tier 2 accepts root-relative
// hrefs and additionally requires a dash in the code so
// single-segment site links cannot qualify. Both tiers accept
// the language-prefix segment the site inserts on localised
// templates (e.g. /en/<CODE>). A block must still contain
// card-img-top, and poster/title extraction is the strict
// parser's own logic, so a fallback item is built exactly
// like a strict one.
function jmParseCardsLoose(html) {
    var titles = {};
    var tRe = /<a\b[^>]*?\shref=["'](?:https?:)?\/\/(?:www\.)?javmenu\.com\/(?:[a-z]{2}\/)?([A-Za-z0-9][A-Za-z0-9-]*)["'][^>]*>\s*<h5[^>]*>[\s\S]*?<p class="card-text[^"]*"[^>]*title="([^"]*)"/gi;
    var tm;
    while ((tm = tRe.exec(html)) !== null) {
        if (!titles[tm[1]]) titles[tm[1]] = jmStripCode(PluginUtils.decodeEntities(tm[2]), tm[1]);
    }
    var tiers = [
        /<a\b[^>]*?\shref=["'](?:https?:)?\/\/(?:www\.)?javmenu\.com\/(?:[a-z]{2}\/)?([A-Za-z0-9][A-Za-z0-9-]*)["'][^>]*>([\s\S]*?)<\/a>/gi,
        /<a\b[^>]*?\shref=["']\/(?:[a-z]{2}\/)?([A-Za-z0-9][A-Za-z0-9-]*)["'][^>]*>([\s\S]*?)<\/a>/gi
    ];
    for (var ti = 0; ti < tiers.length; ti++) {
        var items = [];
        var seen = {};
        var am;
        var re = tiers[ti];
        while ((am = re.exec(html)) !== null) {
            var code = am[1];
            var block = am[2];
            if (block.indexOf("card-img-top") === -1) continue;
            if (ti === 1 && code.indexOf("-") === -1) continue;
            if (seen[code]) continue;
            var img = block.match(/<img[^>]+class="card-img-top[^"]*"[^>]*>/i);
            var poster = "";
            var alt = "";
            if (img) {
                var ds = img[0].match(/data-src="([^"]+)"/i);
                var sr = img[0].match(/\ssrc="([^"]+)"/i);
                if (ds) poster = ds[1];
                else if (sr && sr[1].indexOf("loading") === -1 && sr[1].indexOf("no_preview") === -1) poster = sr[1];
                var al = img[0].match(/alt="([^"]*)"/i);
                if (al) alt = PluginUtils.decodeEntities(al[1]);
            }
            var title = titles[code] || "";
            if (!title && alt) {
                var t = alt;
                if (t.indexOf(code + " - ") === 0) t = t.substring(code.length + 3);
                t = t.replace(/\s*-\s*JAV目錄大全javmenu\.com\s*$/, "");
                title = jmStripCode(t, code);
            }
            if (!title) title = code;
            seen[code] = true;
            items.push({
                id: code,
                title: title,
                posterUrl: PluginUtils.absolutize(poster, JM),
                backdropUrl: PluginUtils.absolutize(poster, JM),
                description: "",
                year: 0,
                quality: "HD",
                episode_current: "",
                lang: ""
            });
        }
        if (items.length > 0) return items;
    }
    return [];
}

function jmPagination(html, itemCount) {
    // FL-489 law: currentPage is the requested page whenever a
    // stash exists; markup is only the fallback.
    var cp = _jmRequestedPage > 0 ? _jmRequestedPage : jmMarkupCurrentPage(html);
    if (cp <= 0) cp = 1;
    var total = jmMarkupTotalPages(html);
    // G1: cap the markup total at the site's true servable
    // depth (JM_MAX_PAGES); totalItems below is computed from
    // this capped total, so it stops overstating the catalogue
    // by the clamp factor (G8).
    if (total > JM_MAX_PAGES) total = JM_MAX_PAGES;
    if (total <= 0) {
        // No pager links: a full page implies a next page exists
        // (measured on search: page 1 exposes no pager links yet
        // page 2 serves results) — report a one-page lookahead;
        // the first short/empty page ends the list.
        total = itemCount >= JM_PAGE_SIZE ? cp + 1 : cp;
    }
    if (total < cp) total = cp;
    return {
        currentPage: cp,
        totalPages: total,
        totalItems: itemCount * total,
        itemsPerPage: itemCount
    };
}

function parseListResponse(html) {
    try {
        var items = jmParseCards(html);
        if (items.length === 0) {
            // Silent tolerant fallback (L-T40): the site serves
            // localised templates whose card anchors differ in
            // form (e.g. an /en/ language prefix); if the loose
            // tiers also find nothing, the list is genuinely
            // empty and an empty result is returned as-is.
            try { items = jmParseCardsLoose(html); } catch (e2) { items = []; }
        }
        return JSON.stringify({ items: items, pagination: jmPagination(html, items.length) });
    } catch (e) {
        var cpE = _jmRequestedPage > 0 ? _jmRequestedPage : 1;
        return JSON.stringify({ items: [], pagination: { currentPage: cpE, totalPages: cpE, totalItems: 0, itemsPerPage: 0 } });
    }
}

function parseSearchResponse(html) {
    // Search results use the identical card markup and pager
    // (measured), so the list parser serves both; the stash was
    // set by getUrlSearch.
    return parseListResponse(html);
}

// =============================================================================
// DETAIL PARSER
// Streams: the player tab list. Each tab anchor carries
// data-source="primary"|"tab" and data-m3u8="<url>"; the primary
// also appears on the <video id="seo-main-video"> tag. Order:
// primary first, then tabs in document order; duplicates removed.
// Every m3u8 becomes its own server (episode id = the m3u8 URL
// itself; parseDetailResponse passes such URLs straight through).
// =============================================================================

function jmExtractStreams(html) {
    var ordered = [];
    var seen = {};
    var primary = "";
    var tagRe = /<a\b[^>]*data-m3u8="([^"]+)"[^>]*>/g;
    var m;
    while ((m = tagRe.exec(html)) !== null) {
        var url = PluginUtils.decodeEntities(m[1]);
        if (!url || url.indexOf(".m3u8") === -1) continue;
        var isPrimary = m[0].indexOf('data-source="primary"') !== -1;
        if (isPrimary && !primary) primary = url;
        if (!seen[url]) { seen[url] = true; ordered.push(url); }
    }
    if (!primary) {
        var vid = html.match(/<video[^>]*data-m3u8="([^"]+)"/i);
        if (vid) primary = PluginUtils.decodeEntities(vid[1]);
    }
    if (!primary) {
        var ld = html.match(/"contentUrl"\s*:\s*"([^"]+\.m3u8[^"]*)"/);
        if (ld) primary = PluginUtils.decodeEntities(ld[1].replace(/\\\//g, "/"));
    }
    if (primary && !seen[primary]) { seen[primary] = true; ordered.unshift(primary); }
    if (primary) {
        var rest = ordered.filter(function (u) { return u !== primary; });
        ordered = [primary].concat(rest);
    }
    return ordered;
}

function parseMovieDetail(html, url) {
    try {
        var code = "";
        var can = html.match(/rel="canonical" href="https:\/\/javmenu\.com\/(?:[a-z]{2}\/)?([A-Za-z0-9-]+)"/i);
        if (can) code = can[1];
        if (!code && url) {
            var um = url.match(/javmenu\.com\/(?:[a-z]{2}\/)?([A-Za-z0-9-]+)/);
            if (um) code = um[1];
        }
        var title = "";
        var ogT = html.match(/property="og:title" content="([^"]+)"/i);
        if (ogT) title = jmStripCode(PluginUtils.decodeEntities(ogT[1]), code);
        if (!title) {
            var h1 = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
            if (h1) title = jmStripCode(PluginUtils.cleanText(h1[1]), code);
        }
        if (!title) title = code;
        var poster = "";
        var ogI = html.match(/property="og:image" content="([^"]+)"/i);
        if (ogI) poster = PluginUtils.decodeEntities(ogI[1]);
        if (!poster) {
            var vp = html.match(/<video[^>]*poster="([^"]+)"/i);
            if (vp) poster = PluginUtils.decodeEntities(vp[1]);
        }
        var desc = "";
        var releaseDate = "";
        var duration = "";
        var descM = html.match(/name="description" content="([^"]*)"/i);
        if (descM) {
            desc = PluginUtils.decodeEntities(descM[1]);
            var rd = desc.match(/(\d{4}-\d{2}-\d{2})/);
            if (rd) releaseDate = rd[1];
            var du = desc.match(/時長(\d+)分鐘/);
            if (du) duration = du[1] + " phút";
            desc = desc.substring(0, 700);
        }
        var casts = [];
        var castRe = /<a class="actress" href="https:\/\/javmenu\.com\/(?:[a-z]{2}\/)?actor\/[A-Za-z0-9]+"[^>]*>([^<]+)<\/a>/g;
        var cm;
        while ((cm = castRe.exec(html)) !== null) {
            var nm = PluginUtils.cleanText(cm[1]);
            if (nm && casts.indexOf(nm) === -1) casts.push(nm);
        }
        var genres = [];
        var genRe = /<a class="genre" href="https:\/\/javmenu\.com\/(?:[a-z]{2}\/)?[a-z]+\/genre\/\d+"[^>]*>([\s\S]*?)<\/a>/g;
        var gm;
        while ((gm = genRe.exec(html)) !== null) {
            var gn = PluginUtils.cleanText(gm[1]);
            if (gn && genres.indexOf(gn) === -1) genres.push(gn);
        }
        var streams = jmExtractStreams(html);
        var servers = streams.map(function (u, i) {
            return {
                name: "Server " + (i + 1),
                episodes: [{ id: u, name: "Full", slug: "full" }]
            };
        });
        return JSON.stringify({
            id: code,
            title: title,
            posterUrl: poster,
            backdropUrl: poster,
            description: desc,
            servers: servers,
            quality: "HD",
            lang: "",
            year: releaseDate ? (parseInt(releaseDate.substring(0, 4)) || 0) : 0,
            rating: 0,
            casts: casts.join(", "),
            director: "",
            category: genres.join(", "),
            status: "",
            duration: duration,
            previewUrl: ""
        });
    } catch (e) {
        return "null";
    }
}

// =============================================================================
// STREAM RESOLUTION
// Two entry shapes reach here:
//  (a) the episode id IS an m3u8 URL (the normal path — the detail
//      parser already extracted every source): pass it through.
//  (b) a detail-page HTML (fallback): extract the tab m3u8s and
//      return the primary plus the rest as alternateURLs for the
//      app-layer pre-flight (missav 1.1.6 / SPEC-136 §3.2 shape).
// Streams were verified to answer 200 with no Referer at all; the
// javmenu Referer + desktop UA below are belt-and-braces for the
// sibling CDNs.
// =============================================================================

var JM_STREAM_HEADERS = { "Referer": "https://javmenu.com/", "User-Agent": DESKTOP_UA };
var JM_MAX_ALTERNATE_URLS = 8;

function jmResolve(html, url) {
    if (url && url.indexOf(".m3u8") !== -1) {
        return { url: url, isEmbed: false, headers: JM_STREAM_HEADERS, subtitles: [] };
    }
    if (html && html.indexOf("#EXTM3U") === 0 && url) {
        return { url: url, isEmbed: false, headers: JM_STREAM_HEADERS, subtitles: [] };
    }
    if (html) {
        var streams = jmExtractStreams(html);
        if (streams.length) {
            return {
                url: streams[0],
                isEmbed: false,
                headers: JM_STREAM_HEADERS,
                subtitles: [],
                alternateURLs: streams.slice(1, 1 + JM_MAX_ALTERNATE_URLS)
            };
        }
    }
    return { url: "", isEmbed: false, headers: {} };
}

function parseDetailResponse(html, url) {
    try {
        return JSON.stringify(jmResolve(html, url));
    } catch (e) {
        return JSON.stringify({ url: "", isEmbed: false, headers: {} });
    }
}

function parseEmbedResponse(html, url) {
    try {
        return JSON.stringify(jmResolve(html, url));
    } catch (e) {
        return JSON.stringify({ url: "", isEmbed: false, headers: {} });
    }
}

function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
