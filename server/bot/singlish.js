// Sinhala written with English letters, the way people really type it: "mama heta enne na", "mta enn bh", "mkd krnne".
// The words are here once with their full spelling; the short spellings (krnna, plwn, khmd) are worked out from them.

// single words: spelling(s) = Sinhala. What stands first wins when a short spelling fits two words.
const PLAIN = `
dnna,dnn=දෙන්න;gnna,gnn=ගන්න;enn=එන්න;ynna,ynn=යන්න;krnna,krnn=කරන්න;krnne=කරන්නේ;blnna,blnn=බලන්න;kynna,kynn,kiynna=කියන්න;hdnna,hdnn=හදන්න;ywnna,ywnn=යවන්න;dnnwa,dnwa,dnnw=දන්නවා;dnne=දන්නේ;innwa,inwa,innw=ඉන්නවා;withr,witr,wtr,wthr=විතර;wthrai=විතරයි;witrk,wthrk=විතරක්;ek=එක;ahnm,ehnam=එහෙනම්;tikth,tikath=ටිකත්;ah,aa=ආ;khdm,khomd,khoma=කොහොමද;hrid,hrida=හරිද;krla,krl=කරලා;krnwa,krnw=කරනවා;krnnm=කරන්නම්;krpu=කරපු;wenne=වෙන්නේ;wnna=වෙන්න;wnwa=වෙනවා;wnne=වෙන්නේ;ynwa=යනවා;ynne=යන්නේ;enwa=එනවා;gyaa,gya=ගියා;thnwa=තියෙනවා;mokk=මොකක්;mkkd,mkdd=මොකක්ද;pdi=පඩි;psse=පස්සේ;rs=රු.;ta=ට;da=ද;ge=ගේ;masekata=මාසෙකට;dawasakata=දවසකට;puuwan,puwan=පුළුවන්
mama,maa=මම;mata=මට;mage,mge=මගේ;mawa=මාව;mamath=මමත්;matath=මටත්;magen=මගෙන්;mang,man,mn=මං;mamada=මමද;matada=මටද;mageth=මගේත්
oya,oyaa=ඔයා;oyata=ඔයාට;oyage=ඔයාගේ;oyawa=ඔයාව;oyagen=ඔයාගෙන්;oyath=ඔයාත්;oyatath=ඔයාටත්;oyata=ඔයාට;oyala=ඔයාලා;oyalata=ඔයාලට;oyalage=ඔයාලගේ;oyada=ඔයාද
eya,eyaa=එයා;eyata=එයාට;eyage=එයාගේ;eyawa=එයාව;eyagen=එයාගෙන්;eyath=එයාත්;eyala=එයාලා;eyalata=එයාලට;eyalage=එයාලගේ;eyada=එයාද
api=අපි;apita=අපිට;ape=අපේ;apiwa=අපිව;apen=අපෙන්;apith=අපිත්;apitath=අපිටත්;umba=උඹ;umbata=උඹට;umbe=උඹේ;umbala=උඹලා;umbalata=උඹලට;umbath=උඹත්;uba=උඹ;ubata=උඹට;ube=උඹේ
oba=ඔබ;obata=ඔබට;obage=ඔබගේ;obathuma=ඔබතුමා;obathumata=ඔබතුමාට;eyi=ඒයි;un=උන්;unta=උන්ට;unge=උන්ගේ;ohu=ඔහු;ohuta=ඔහුට;ohuge=ඔහුගේ;aya=අය;ayata=අයට;ayage=අයගේ;minihek=මිනිහෙක්;miniha=මිනිහා;minihata=මිනිහට;minissu=මිනිස්සු;minissunta=මිනිස්සුන්ට
machan,machang,machn,mchn,mcn=මචං;ban,bn,bang=බං;malli=මල්ලි;mallita=මල්ලිට;ayya=අයියා;ayyata=අයියට;akka=අක්කා;akkata=අක්කට;nangi=නංගි;nangita=නංගිට;amma=අම්මා;ammata=අම්මට;ammage=අම්මගේ;thaththa,tatta=තාත්තා;thaththata=තාත්තට;thaththage=තාත්තගේ;putha=පුතා;duwa=දුව;puthata=පුතාට;duwata=දුවට;lamaya=ළමයා;lamai=ළමයි;lamayata=ළමයට;aththa=ඇත්ත;achchi=ආච්චි;siya=සීයා;mama=මම;nanda=නැන්දා;bappa=බාප්පා;yaluwa=යාළුවා;yaluwo=යාළුවෝ;yaluwek=යාළුවෙක්;yaluwata=යාළුවාට;kella=කෙල්ල;kellek=කෙල්ලෙක්;kolla=කොල්ලා;kollek=කොල්ලෙක්;kollo=කොල්ලෝ;gani=ගෑනි;mahaththaya=මහත්තයා;nona=නෝනා;nonata=නෝනාට;sudu=සුදු;sudda=සුද්දා;manika=මැණික;rathu=රතු;pana=පණ;pata=පාට
eka=එක;ekak,ekk=එකක්;ekata=එකට;eke=එකේ;eken=එකෙන්;ekath=එකත්;ekama=එකම;ekakma=එකක්ම;ekada=එකද;ekakda=එකක්ද;ekakata=එකකට;ekaka=එකක;eki=එකී;ekko=එක්කෝ;ekka=එක්ක;ekkama=එක්කම;ekala=ඒකලා;ekat=එකත්;ekane=එකනෙ;ekamai=එකමයි;ekkenek=එක්කෙනෙක්;kenek=කෙනෙක්;kenekta=කෙනෙක්ට;kenekge=කෙනෙක්ගේ;kena=කෙනා;kenata=කෙනාට;kenage=කෙනාගේ;kattiya=කට්ටිය
meka=මේක;mekata=මේකට;meke=මේකේ;meken=මේකෙන්;mekath=මේකත්;mekada=මේකද;mekai=මේකයි;mewa=මේවා;mewata=මේවට;mewage=මේවගේ;mewath=මේවත්;me,mee=මේ;meya=මෙයා;meyata=මෙයාට;meyage=මෙයාගේ;methana=මෙතන;methanata=මෙතනට;methanin=මෙතනින්;mehe=මෙහෙ;mehata=මෙහාට;mehema=මෙහෙම;mehemai=මෙහෙමයි;menna=මෙන්න;mechchara=මෙච්චර;mewwa=මේවා
eeka=ඒක;ekai=ඒකයි;ewa=ඒවා;ewata=ඒවට;ewage=ඒවගේ;ewath=ඒවත්;ewagen=ඒවගෙන්;e,ee=ඒ;ethana=එතන;ethanata=එතනට;ethanin=එතනින්;ehe=එහෙ;ehata=එහාට;ehema=එහෙම;ehemai=එහෙමයි;ehemada=එහෙමද;ehenam,ehnm=එහෙනම්;ethakota=එතකොට;ethakan=එතකන්;ethakam=එතකම්;ena=එන;echchara=එච්චර;echcharai=එච්චරයි;eth=ඒත්;ehemath=එහෙමත්;ehemanam=එහෙමනම්;enisa=ඒ නිසා;enam=එනම්
oka=ඕක;okata=ඕකට;oke,okeh=ඕකේ;oken=ඕකෙන්;okath=ඕකත්;okama=ඕකම;okada=ඕකද;okai=ඕකයි;owa=ඕවා;owata=ඕවට;othana=ඔතන;othanata=ඔතනට;ohe=ඔහේ;ohoma=ඔහොම;ohomai=ඔහොමයි;ohomada=ඔහොමද;onna=ඔන්න;ochchara=ඔච්චර;oya=ඔයා;araka=අරක;arakata=අරකට;arake=අරකේ;araken=අරකෙන්;arawa=අරවා;arawata=අරවට;ara=අර;araya=අරයා;arayata=අරයට;arayage=අරයගේ;arehe=අරෙහෙ;arahe=අරහෙ;arema=අරෙම;anna=අන්න;arathana=අරතන;arama=අරම
ona,oona,one,oni,onee,oney=ඕනේ;onada,oneda,onida=ඕනද;onanam=ඕන නම්;onama=ඕනම;onna=ඔන්න;onema=ඕනෙම;onne=ඕන්නේ;epa=එපා;epaa=එපා;epada=එපාද;epai=එපා;owu=ඔව්;ow,ov=ඔව්;owwa=ඔව්ව
na,nah,naa,nehe,naha,nehee,nane,naehae=නෑ;nah=නෑ;neda,nedda,needa=නේද;ne,nee=නේ;nam,nm=නම්;nadda,neddha=නැද්ද;nathi,nethi,nati,neti=නැති;nathuwa,nethuwa,natuwa,netuwa,nathuva=නැතුව;nathnam,nethnam,natnam,netnam=නැත්නම්;nathi unath=නැති උනත්;nathida,nethida=නැතිද;nathiwa=නැතිව;nathiunoth=නැති වුණොත්;newei,newe,neme,nemei,neweyi=නෙවෙයි;nathi=නැති;naththam,neththam=නැත්තම්;nathath=නැතත්;nethe=නැතේ;nathte=නැත්තේ
puluwan,puluvan,plwn,pluwan,plvn=පුළුවන්;puluwanda,plwnd,puluwnd=පුළුවන්ද;puluwannam=පුළුවන්නම්;puluwana=පුළුවන්;puluwani=පුළුවනි;bari,beri=බැරි;barida,berida=බැරිද;bariwa=බැරිව;barinam=බැරිනම්;bariwuna,beriwuna=බැරි වුණා;bariuna=බැරි වුණා;baa,ba,be,bae,bha,bh,baha,beha,behe,behee=බැහැ;hakiyi=හැකියි;hakida=හැකිද;hakinam=හැකිනම්
kohomada,khmda,khmd,kohomda,khomada,kohmd,khomda=කොහොමද;kohoma=කොහොම;kohomath=කොහොමත්;kohomahari=කොහොමහරි;kohomat=කොහොමත්;mokada,mkd,mokda,mokd=මොකද;mokadda,mokakda,mokakd=මොකක්ද;mokak,mokk=මොකක්;moko,mko=මොකෝ;mokakhari=මොකක්හරි;mokata=මොකට;mokatada=මොකටද;monawada,mnwd=මොනවද;monawa=මොනවා;monawath=මොනවත්;monawahari=මොනවාහරි;mona=මොන;mokawath,mokuth,mukuth,mkth,mukut=මුකුත්;mokekda=මොකෙක්ද;mokaada=මොකාද;moda=මෝඩ;mokadduwune=මොකද වුණේ;mokadda=මොකක්ද;mkada=මොකද;mokadkaranne=මොකද කරන්නේ;moken=මොකෙන්;mokenda=මොකෙන්ද;mokenada=මොකෙන්ද
kawda,kauda,kwd,kawuda=කවුද;kauru=කවුරු;kauruth,kawruth,kawuruth,kauruwath=කවුරුත්;kauruhari=කවුරුහරි;kawruda=කවුරුද;kaage=කාගේ;kageda,kaageda=කාගෙද;kaata=කාට;katada,kaatada=කාටද;kaatath=කාටත්;kaawada=කාවද;kagen=කාගෙන්;kawadda=කවද්ද;kawadada,kwdd=කවදද;kawada=කවද;kawadahari=කවදාහරි;kawadath=කවදාවත්;kawadawath=කවදාවත්;keeyada,kiyada,kiyda=කීයද;keeyatada,kiyatada=කීයටද;kiyak=කීයක්;kiyakda=කීයක්ද;keedenek=කීදෙනෙක්;keedenada=කීදෙනාද
koheda,kohd,kheda=කොහෙද;kohe,kohee=කොහේ;kohata=කොහාට;kohetada=කොහෙටද;kohenda=කොහෙන්ද;kohewath=කොහේවත්;kohehari=කොහේහරි;kothanada,kotanada=කොතනද;kothana=කොතන;kothanin=කොතනින්;kochchara,kchchr,kochara=කොච්චර;kochcharada,kocharada=කොච්චරද;koi=කොයි;koyi=කොයි;koika=කොයි එක;koikada=කොයි එකද;kow,ko,koo=කෝ;kopamana=කොපමණ;ai,aii,ayi,eyi=ඇයි;aida=ඇයිද;ei=ඒයි
heta,hta=හෙට;hetath=හෙටත්;hetama=හෙටම;hetada=හෙටද;hetata=හෙටට;ada=අද;adata=අදට;adath=අදත්;adama=අදම;adada=අදද;adai=අදයි;iye,eeye,iiye=ඊයේ;iyeth=ඊයෙත්;dan,den,daen=දැන්;danma,denma=දැන්ම;danata,denata=දැනට;danath,denath=දැනුත්;danuth=දැනුත්;dannam=දන්නම්;passe,pase=පස්සේ;passeda=පස්සෙද;passen=පස්සෙන්;kalin,klin=කලින්;kalinma=කලින්ම;kalinuth=කලින්නුත්;issella=ඉස්සෙල්ලා;issara=ඉස්සර;issaraha=ඉස්සරහ;anidda=අනිද්දා;pereda=පෙරේදා;perayda=පෙරේදා;ude=උදේ;udeta=උදේට;udin=උඩින්;uda=උඩ;dawal=දවල්;dawalta=දවල්ට;hawasa=හවස;hawasata=හවසට;hawas=හවස්;re=රෑ;raa=රෑ;reta=රෑට;rata=රට;rate=රටේ;rataa=රටා;dawasa=දවස;dawase=දවසේ;dawasak=දවසක්;dawas=දවස්;dawasata=දවසට;hamadama,hemadama=හැමදාම;hamawelema=හැම වෙලේම;hama,hema=හැම;hamoma,hemoma=හැමෝම;hamotama,hemotama=හැමෝටම;sathiya=සතිය;sathiye=සතියේ;sathiyak=සතියක්;masaya=මාසය;masayak=මාසයක්;mase=මාසේ;masayakata=මාසයකට;masa=මාස;awurudda,aurudda=අවුරුද්ද;awruddak=අවුරුද්දක්;awrudu,awurudu=අවුරුදු;sanda=සඳ;welawa=වෙලාව;welawata=වෙලාවට;welawak=වෙලාවක්;welawe=වෙලාවේ;welawakin=වෙලාවකින්;wele=වෙලේ;wela=වෙලා;paya=පැය;payak=පැයක්;payen=පැයෙන්;payakin=පැයකින්;winadiyak=විනාඩියක්;winadi,vinadi=විනාඩි;thappara=තප්පර;ikmanata,ikmnt,ikmanin=ඉක්මනට;ikman=ඉක්මන්;parakku=පරක්කු;pramada=ප්‍රමාද;sanduda=සඳුදා;angaharuwada=අඟහරුවාදා;badada=බදාදා;brahaspathinda=බ්‍රහස්පතින්දා;sikurada=සිකුරාදා;senasurada=සෙනසුරාදා;irida=ඉරිදා
hari,hri,harii=හරි;harida,hrd,hrida=හරිද;hariyata,hryta=හරියට;hariyatama=හරියටම;hariyanne=හරියන්නේ;hariyai=හරියයි;hariyanawa=හරියනවා;hariyawi=හරියාවි;hariye=හරියේ;hariya=හරිය;hariyak=හරියක්;honda,hnda=හොඳ;hondai,hndai=හොඳයි;hondata=හොඳට;hondatama=හොඳටම;hondada=හොඳද;hondama=හොඳම;hondayi=හොඳයි;hodai=හොඳයි;hodata=හොඳට;hoda=හොඳ;narakai=නරකයි;naraka=නරක;narakata=නරකට;lassanai,lasanai=ලස්සනයි;lassana,lasana=ලස්සන;lassanata=ලස්සනට;lokui=ලොකුයි;loku=ලොකු;lokuwata=ලොකුවට;podi=පොඩි;podiyata=පොඩියට;poddak=පොඩ්ඩක්;podda=පොඩ්ඩ;tikak=ටිකක්;tika=ටික;tikakin=ටිකකින්;tikata=ටිකට;godak,gdk,godk=ගොඩක්;godakma=ගොඩක්ම;goda=ගොඩ;hugak=හුඟක්;huga=හුඟ;wadi=වැඩි;wadiya=වැඩිය;wadiyen=වැඩියෙන්;wedi=වැඩි;wadiyenma=වැඩියෙන්ම;adui=අඩුයි;adu=අඩු;aduwen=අඩුවෙන්;aduma=අඩුම;athi,ethi=ඇති;athida,ethida=ඇතිද;athiwei=ඇතිවෙයි;aththa,eththa=ඇත්ත;aththatama,eththatama=ඇත්තටම;aththata=ඇත්තට;boru=බොරු;boruwak=බොරුවක්;boruwata=බොරුවට;boruda=බොරුද;aluth,alut=අලුත්;aluthin=අලුතින්;aluthma=අලුත්ම;parana=පරණ;lesi=ලේසි;lesiyi=ලේසියි;lesiyen=ලේසියෙන්;amarui=අමාරුයි;amaru=අමාරු;amaruda=අමාරුද;mahansi=මහන්සි;mahansii=මහන්සියි;badagini=බඩගිනි;thibaha=තිබහ;nidimatha=නිදිමත;asanipai=අසනීපයි;asanipa=අසනීප;una=උණ;ledak=ලෙඩක්;leda=ලෙඩ;bada=බඩ;olu=ඔළුව;oluwa=ඔළුව;ridenawa=රිදෙනවා;behet,beheth=බේත්;beth=බේත්
godak=ගොඩක්;sthuthi,isthuthi,istuti,stuti,sthuthiyi=ස්තූතියි;bohoma=බොහොම;boho=බොහෝ;karunakara,krnkrla,karunakarala=කරුණාකරලා;samawenna=සමාවෙන්න;samawa=සමාව;kamak,kmk=කමක්;kamakna,kamaknehe=කමක් නෑ;kamaknadda=කමක් නැද්ද;ayubowan=ආයුබෝවන්;suba=සුබ;subha=සුභ;udasanak=උදෑසනක්;rathriyak=රාත්‍රියක්;dawasak=දවසක්;budu=බුදු;saranai=සරණයි;pihitai=පිහිටයි;thunuruwan=තෙරුවන්;jesu=ජේසු;deyyo=දෙයියෝ;deviyo=දෙවියෝ;aniwa,aniwaren,aniwaryen=අනිවාර්යෙන්;anthima=අන්තිම;anthimata=අන්තිමට;palaweni=පළවෙනි;deweni=දෙවෙනි;mulin=මුලින්;mulinma=මුලින්ම;ilaga=ඊළඟ;ilagata=ඊළඟට;eelanga=ඊළඟ;eelangata=ඊළඟට;itapasse,eetapasse=ඊට පස්සේ;itath=ඊටත්
saha=සහ;hama=හැම;namuth=නමුත්;habai,hebei,habei=හැබැයි;nisa=නිසා;nisai=නිසයි;nisada=නිසාද;hinda=හින්දා;wage,vge=වගේ;wageda=වගේද;wagema=වගේම;wath=වත්;witharai,wtharai=විතරයි;witharak=විතරක්;withara=විතර;witharada=විතරද;wenas=වෙනස්;wenasa=වෙනස;wena=වෙන;wenama=වෙනම;wenekak=වෙන එකක්;wenuwen=වෙනුවෙන්;gana=ගැන;genada=ගැනද;ganada=ගැනද;anuwa=අනුව;athara=අතර;athule=ඇතුළේ;athulata=ඇතුළට;athulatha=ඇතුළත;eliye=එළියේ;eliyata=එළියට;yata=යට;yatin=යටින්;langa=ළඟ;langata=ළඟට;langadi=ළඟදි;langama=ළඟම;athata=අතට;atha=අත;durai=දුරයි;dura=දුර;pahala=පහළ;pahalata=පහළට;ihala=ඉහළ;wame=වමේ;dakune=දකුණේ;kelin=කෙළින්;kelinma=කෙළින්ම;witharama=විතරම;okkoma,okkma,okkomala=ඔක්කොම;okkomata=ඔක්කොමට;okkotama=ඔක්කොටම;serama,seerama=සේරම;serma=සේරම;anith,anik=අනිත්;anika=අනික;anithaya=අනිත් අය;kisima=කිසිම;kisi=කිසි;kisideyak=කිසිදෙයක්;samahara=සමහර;samaharak=සමහරක්;samaharawita=සමහරවිට;samaharawelawata=සමහර වෙලාවට;nikan,nikang=නිකං;nikama=නිකම්ම;nikam=නිකම්;ithin,itin,ithn=ඉතින්;ithuru=ඉතුරු;ithuruwa=ඉතුරුව;thawa,tawa,thwa=තව;thama,tama=තාම;thamai,tamai,thmai=තමයි;thaamath=තාමත්;thamath=තාමත්;thawath=තවත්;thawama=තවම;thawada=තවද;aye,aaye,ayeth,aayeth=ආයෙත්;aayi=ආයි;ayema=ආයෙම;aapahu=ආපහු;apahu,aphu=ආපහු;ekaparama=එකපාරම;ekapara=එකපාර;para=පාර;parak=පාරක්;parata=පාරට;pare=පාරේ;deparak=දෙපාරක්;digatama=දිගටම;digata=දිගට;diga=දිග;ganan=ගණන්;gana=ගැන;gaana=ගාණ;ganak=ගාණක්;gaanak=ගාණක්;ganata=ගාණට;mila=මිල;milata=මිලට;milak=මිලක්;labai=ලාබයි;laba=ලාබ;labeta=ලාබෙට
salli,sally,sli=සල්ලි;sallida=සල්ලිද;rupiyal=රුපියල්;rupiyalak=රුපියලක්;dahasak=දහසක්;dahas=දහස්;dahak=දහක්;dahaya=දහය;lakshayak=ලක්ෂයක්;lakshaya=ලක්ෂය;laksha=ලක්ෂ;siyayak=සියයක්;siyaya=සියය;seeya=සීය;dekak=දෙකක්;dekakin=දෙකකින්;dekakata=දෙකකට;deka=දෙක;dekama=දෙකම;dekata=දෙකට;dennama=දෙන්නම;dennek=දෙන්නෙක්;dennata=දෙන්නට;thunak=තුනක්;thuna=තුන;thunama=තුනම;thunata=තුනට;thunakin=තුනකින්;hathara=හතර;hatharak=හතරක්;hatharata=හතරට;paha=පහ;pahak=පහක්;pahata=පහට;haya=හය;hayak=හයක්;hayata=හයට;hatha=හත;hathak=හතක්;hathata=හතට;ata=අට;atak=අටක්;atata=අටට;namaya=නවය;nawaya=නවය;wissa=විස්ස;wissak=විස්සක්;thiha=තිහ;thihak=තිහක්;hathaliha=හතළිහ;panaha=පනහ;panahak=පනහක්;baagayak=බාගයක්;baage=බාගේ;kaalak=කාලක්
gedara,gdr=ගෙදර;gederata,gedarata=ගෙදරට;gedarin=ගෙදරින්;gedaradi=ගෙදරදි;gewal=ගෙවල්;geya=ගෙය;geyak=ගෙයක්;gee=ගේ;kamare=කාමරේ;kamaraya=කාමරය;kamarayak=කාමරයක්;kade=කඩේ;kadeta=කඩේට;kadayak=කඩයක්;kadaya=කඩය;kadawal=කඩවල්;iskole,isskole=ඉස්කෝලේ;iskoleta=ඉස්කෝලෙට;pansala=පන්සල;pansalata=පන්සලට;palliya=පල්ලිය;ispiritale=ඉස්පිරිතාලේ;rohala=රෝහල;gama=ගම;gamata=ගමට;nagaraya=නගරය;lankawa=ලංකාව;lankawe=ලංකාවේ;lankawata=ලංකාවට;colombata=කොළඹට;kolamba=කොළඹ;kolambata=කොළඹට;mahanuwara=මහනුවර;galle=ගාල්ල;gaalla=ගාල්ල;yapanaya=යාපනය;kurunagala=කුරුණෑගල;anuradhapura=අනුරාධපුර;negombo=මීගමුව;meegamuwa=මීගමුව;ratnapura=රත්නපුර;lokaya=ලෝකය;lokaye=ලෝකයේ
wada,weda=වැඩ;wadak,wedak=වැඩක්;wadata,wedata=වැඩට;wade,wede=වැඩේ;wadai=වැඩයි;wadada=වැඩද;wadapala=වැඩපළ;wadakaranna=වැඩ කරන්න;wadakaranawa=වැඩ කරනවා;rassawa=රස්සාව;rassawak=රස්සාවක්;rassawata=රස්සාවට;padiya=පඩිය;padi=පඩි;niwadu=නිවාඩු;niwaduwak=නිවාඩුවක්;niwaduwa=නිවාඩුව;niwaduwata=නිවාඩුවට;udawwak=උදව්වක්;udaw=උදව්;udawu=උදව්;udauwak=උදව්වක්;udawwa=උදව්ව;prashnayak=ප්‍රශ්නයක්;prashnaya=ප්‍රශ්නය;prashna=ප්‍රශ්න;prasnayak=ප්‍රශ්නයක්;prashne=ප්‍රශ්නේ;awula=අවුල;awlak=අවුලක්;awulak=අවුලක්;awul=අවුල්;aulak=අවුලක්;aul=අවුල්;aulda=අවුල්ද;karadarayak=කරදරයක්;karadara=කරදර;ganudenuwa=ගනුදෙනුව;badu=බඩු;baduwak=බඩුවක්;baduwa=බඩුව;baduwata=බඩුවට;deyak=දෙයක්;deya=දෙය;dewal=දේවල්;dewalak=දේවලක්;dewalata=දේවල් වලට;deyakata=දෙයකට;de=දේ;deyakda=දෙයක්ද;karanaya=කාරණය;karanawak=කාරණාවක්;hethuwa=හේතුව;hethuwak=හේතුවක්;adahasa=අදහස;adahasak=අදහසක්;widiha,vidiha=විදිහ;widihata,widiyata,vidiyata,widihta=විදිහට;widihak=විදිහක්;widiya=විදිය;kramaya=ක්‍රමය;kramayak=ක්‍රමයක්;karana=කරන;
katha=කතා;kathawa=කතාව;kathawak=කතාවක්;kathakara=කතා කර;kathakaranna=කතා කරන්න;kathakaranawa=කතා කරනවා;katha karanna=කතා කරන්න;kathakarala=කතා කරලා;kathakaramu=කතා කරමු;kathakarannam=කතා කරන්නම්;wachanaya=වචනය;wachanayak=වචනයක්;wachana,vachana=වචන;nama=නම;namak=නමක්;namata=නමට;lipinaya=ලිපිනය;ankaya=අංකය;ankayak=අංකයක්;liyuma=ලියුම;liyumak=ලියුමක්;pothak=පොතක්;potha=පොත;poth=පොත්;potho=පොතේ;pinthuraya,pinturaya=පින්තූරය;pinthurayak=පින්තූරයක්;pinthura,pintura=පින්තූර;sinduwa=සින්දුව;sinduwak=සින්දුවක්;sindu=සින්දු;sindu ahanna=සින්දු අහන්න;chithrapatiya=චිත්‍රපටිය;chithrapatiyak=චිත්‍රපටියක්;awankawa=අවංකව;sinhala,singhala,sinhla=සිංහල;sinhalen=සිංහලෙන්;ingrisi=ඉංග්‍රීසි;ingrisiyen=ඉංග්‍රීසියෙන්;demala=දෙමළ;bashawa=භාෂාව;bashawak=භාෂාවක්
kema,keema,kaema=කෑම;kemata=කෑමට;kemada=කෑමද;bath=බත්;bathuth=බතුත්;paan=පාන්;panta=පාන්ට;thee=තේ;theyak=තේ එකක්;kopi=කෝපි;wathura,watura=වතුර;kiri=කිරි;seeni=සීනි;lunu=ලුණු;miris=මිරිස්;malu=මාළු;mas=මස්;kukul=කුකුල්;biththara=බිත්තර;elawalu=එළවළු;palathuru=පලතුරු;kesel=කෙසෙල්;pol=පොල්;parippu=පරිප්පු;kottu=කොත්තු;indiappa=ඉඳිආප්ප;aappa=ආප්ප;rasai=රසයි;rasa=රස;rasada=රසද;sarama=සැරම;sarai=සැරයි;pani=පැණි;kaala=කාලා;kawada=කෑවද;kewada=කෑවද;kaawa=කෑවා;bonna=බොන්න
adare,aadare,adhare=ආදරේ;adarei,aadarei,adarey=ආදරෙයි;adaraya=ආදරය;adarayak=ආදරයක්;adaren=ආදරෙන්;asai=ආසයි;asada=ආසද;asawa=ආසාව;asa=ආස;kamathi,kemathi=කැමති;kamathida=කැමතිද;kamathii=කැමතියි;akamathi=අකමැති;sathutui=සතුටුයි;sathutu=සතුටු;sathuta=සතුට;sathutin=සතුටින්;dukai=දුකයි;duka=දුක;dukak=දුකක්;dukata=දුකට;tharahai=තරහයි;tharaha=තරහ;tharahin=තරහින්;tharahada=තරහද;bayai=බයයි;baya=බය;bayada=බයද;lajjai=ලැජ්ජයි;lajja=ලැජ්ජා;palui=පාළුයි;palu=පාළු;hinawa=හිනාව;hina=හිනා;hithata=හිතට;hitha=හිත;hithe=හිතේ;hithin=හිතින්;hithak=හිතක්;puduma=පුදුම;pudumai=පුදුමයි;pissu=පිස්සු;pissuda=පිස්සුද;pissek=පිස්සෙක්;modaya=මෝඩයා;modayek=මෝඩයෙක්;moda=මෝඩ;gon=ගොන්;manussakama=මනුස්සකම;wishwasa=විශ්වාස;wishwase=විශ්වාසේ;wishwasai=විශ්වාසයි;wishwasada=විශ්වාසද;mathaka=මතක;mathakai=මතකයි;mathakada=මතකද;mathakaya=මතකය;amathaka=අමතක;amathakawuna=අමතක වුණා;balaporoththu=බලාපොරොත්තු;balaporoththuwa=බලාපොරොත්තුව
yanne=යන්නේ;danne=දන්නේ;dannawa,danwa=දන්නවා;dannawada=දන්නවද;dannada=දන්නද;dannema=දන්නෙම;dannam=දන්නම්;dannene=දන්නේ නෑ;danna=දාන්න;daanna=දාන්න;danaganna=දැනගන්න;danagannona=දැනගන්න ඕන;danagaththa=දැනගත්තා;danagena=දැනගෙන;danenawa=දැනෙනවා;danuna=දැනුණා;danagena hitiya=දැනගෙන හිටියා
innawa=ඉන්නවා;innawada=ඉන්නවද;inne=ඉන්නේ;inneda=ඉන්නෙද;inna=ඉන්න;innada=ඉන්නද;innam=ඉන්නම්;innakota=ඉන්නකොට;innako=ඉන්නකෝ;innath=ඉන්නත්;innanam=ඉන්නවා නම්;hitiya=හිටියා;hitiye=හිටියේ;hitiyada=හිටියද;hitiyath=හිටියත්;hitiyanam=හිටියා නම්;hitapu=හිටපු;hitan=හිටං;idala,indala=ඉඳලා;indan,idan,idn=ඉඳන්;imu=ඉමු;imuda=ඉමුද;indagena=ඉඳගෙන;indaganna=ඉඳගන්න;inda=ඉඳ;hitinna=හිටින්න;idagena=ඉඳගෙන
tiyenawa,thiyenawa,thynwa,tyenawa,tynwa=තියෙනවා;tiyenawada,thiyenawada,tynwd=තියෙනවද;tiyenne,thiyenne,tynne=තියෙන්නේ;tiyenneda=තියෙන්නෙද;tiyena,thiyena=තියෙන;tiyenakan=තියෙනකන්;tiyenawanam,thiyenawanam=තියෙනවා නම්;tiyeddi=තියෙද්දි;tiyenakota=තියෙනකොට;tiyenath=තියෙනත්;tibba,thibba=තිබ්බා;tibbada=තිබ්බද;tibbe=තිබ්බේ;tibbanam=තිබ්බා නම්;tibbath=තිබ්බත්;tibboth=තිබ්බොත්;tibuna,thibuna=තිබුණා;tibunada=තිබුණද;tibune,thibune=තිබුණේ;tibunath=තිබුණත්;tibunoth=තිබුණොත්;tibila=තිබිලා;tiyei=තියෙයි;tiyewi=තියේවි;tiyeida=තියෙයිද;tiyanna one=තියන්න ඕනේ;thiyei=තියෙයි
wei,wey=වෙයි;weida=වෙයිද;wewi=වේවි;wewa=වේවා;wuna,una,unaa,vuna=වුණා;wunada,unada,vunada=වුණාද;wune,une,vune=වුණේ;wuneda,uneda=වුණෙද;wunath,unath=වුණත්;wunoth,unoth=වුණොත්;wunanam,unanam=වුණා නම්;wuna nam=වුණා නම්;unama=වුණාම;wunama=වුණාම;wela,vela=වෙලා;welada=වෙලාද;welath=වෙලත්;wechcha=වෙච්ච;wunu=වුණු;unu=වුණු;wennath=වෙන්නත්;wennaba=වෙන්න බෑ;wennepa=වෙන්න එපා;wenna=වෙන්න;wenne=වෙන්නේ;wenneda=වෙන්නෙද;wenawa=වෙනවා;wenawada=වෙනවද;wenawanam=වෙනවා නම්;wenada=වෙනද;wenakota=වෙනකොට;wenakan=වෙනකන්;weddi=වෙද්දි;wenamu=වෙමු;wemu=වෙමු;wennam=වෙන්නම්;wenda=වෙන්න;wechchi=වෙච්චි
giya,giyaa=ගියා;giyada=ගියාද;giye=ගියේ;giyeda=ගියෙද;giyath=ගියත්;giyoth=ගියොත්;giyama=ගියාම;giyanam=ගියා නම්;gihin,gihn=ගිහින්;gihilla=ගිහිල්ලා;gihillada=ගිහිල්ලද;gihinda=ගිහින්ද;giyapu=ගියපු;yai=යයි;yaida=යයිද;yawi=යාවි;palayan=පලයං;yan=යං;yang=යං;yamu=යමු;yamuda=යමුද;yamuko=යමුකෝ;yaddi=යද්දි;yana=යන;yanakota=යනකොට;yanakan=යනකන්;yanagaman=යනගමන්;yannaba=යන්න බෑ;yanda=යන්න
awa,aawa=ආවා;awada,aawada=ආවද;awe,aawe=ආවේ;aweda=ආවෙද;awath=ආවත්;awoth=ආවොත්;awama=ආවම;awanam=ආවා නම්;awith,evith,awth=ඇවිත්;awilla,evilla,awlla=ඇවිල්ලා;awillada=ඇවිල්ලද;apu,aapu=ආපු;ei,eyi=එයි;eida=එයිද;ewi=ඒවි;waren,wren=වරෙං;warenko=වරෙංකෝ;enda=එන්න;emu=එමු;eddi=එද්දි;enakota=එනකොට;enakan=එනකන්;enakam=එනකම්;enagaman=එනගමන්;ennaba=එන්න බෑ;ennako=එන්නකෝ
dunna=දුන්නා;dunnada=දුන්නද;dunne=දුන්නේ;dunnath=දුන්නත්;dunnoth=දුන්නොත්;dunnama=දුන්නම;dila,deela,dilaa=දීලා;dilada=දීලද;dipan=දීපං;dipu,deepu=දීපු;dei=දෙයි;deida=දෙයිද;demu=දෙමු;dewi=දේවි;denawanam=දෙනවා නම්;diyan,dyn=දියං;dennako=දෙන්නකෝ
gaththa,gatta,gththa,gattha=ගත්තා;gaththada=ගත්තද;gaththe=ගත්තේ;gaththath=ගත්තත්;gaththoth=ගත්තොත්;gaththama=ගත්තම;aran,arn,arang=අරන්;arang enna=අරන් එන්න;aragena=අරගෙන;gannam=ගන්නම්;gaththapu=ගත්තපු;ganin=ගනිං;gamu=ගමු;gamuda=ගමුද;ganne=ගන්නේ;genawa=ගේනවා;genna=ගේන්න;gena=ගේන;gennada=ගේන්නද;genne=ගේන්නේ;gennam=ගේන්නම්;geenna=ගේන්න;genath=ගෙනත්;genalla=ගෙනල්ලා;genapu=ගෙනාපු;genihin=ගෙනිහින්;geniyanna=ගෙනියන්න;geniyanawa=ගෙනියනවා;genichcha=ගෙනිච්චා;gen=ගෙන්;gawa=ගාව;gaawata=ගාවට
karai=කරයි;karaida=කරයිද;karawi=කරාවි;karapan,krpn,krpan=කරපං;kerenawa=කෙරෙනවා;keruna=කෙරුණා;keruwa=කෙරුවා;keruwe=කෙරුවේ;karaddi=කරද්දි;karoth=කරොත්;keruwoth=කෙරුවොත්;kaloth=කළොත්;kalama=කළාම;kalath=කළත්;karath=කරත්;karama=කරාම;kara=කර;karaa=කරා;karanam=කරා නම්;karannaba=කරන්න බෑ;karannepa=කරන්න එපා;karanna one=කරන්න ඕනේ;karaganna=කරගන්න;karannako=කරන්නකෝ;kala=කළා;kalaa=කළා;kaladha=කළාද;kalada=කළාද;kale=කළේ;kaleda=කළේද;kalane=කළානේ;karanne=කරන්නේ
kiwwa,kiuwa,kiwa,kwwa=කිව්වා;kiwwada=කිව්වද;kiwwe,kiuwe,kiwwee=කිව්වේ;kiwwath=කිව්වත්;kiwwoth=කිව්වොත්;kiwwama=කිව්වම;kiwwanam=කිව්වා නම්;kiyala,kyla,kiyla,kila=කියලා;kiyalada=කියලද;kiyapan,kyapn=කියපං;kiyapu=කියපු;kiyai=කියයි;kiyawi=කියාවි;kiyannako=කියන්නකෝ;kiyawanna=කියවන්න;kiyawala=කියවලා;kiyewwa=කියෙව්වා;kiyawanawa=කියවනවා;kiyawuna=කියවුණා;kiyannath=කියන්නත්
balapan,blpn=බලපං;balaganna=බලාගන්න;balagena=බලාගෙන;balagaththa=බලාගත්තා;balai=බලයි;baluwoth=බැලුවොත්;baluwama=බැලුවම;balannako=බලන්නකෝ;dakkai=දැක්කයි;dakka,dekka=දැක්කා;dakke,dekke=දැක්කේ;dakkada,dekkada=දැක්කද;dakapu=දැකපු;dakala=දැකලා;dakinna=දකින්න;dakinawa=දකිනවා;pena=පේන;penna=පේන්න;penawa=පේනවා;penawada=පේනවද;penne=පේන්නේ;penena=පෙනෙන;penuna=පෙනුණා;ahapan=අහපං;ehenawa=ඇහෙනවා;ehuna,ahuna=ඇහුණා;ehenawada=ඇහෙනවද;ahenawa=ඇහෙනවා;yawapan=යවපං;hithenawa=හිතෙනවා;hithuna=හිතුණා;hithenne=හිතෙන්නේ;hithanne=හිතන්නේ;hambuna,hamba=හම්බුණා;hambunada=හම්බුණද;hambenna=හම්බෙන්න;hambenawa=හම්බෙනවා;hambemu=හම්බෙමු;hambawenna=හම්බවෙන්න;hambune=හම්බුණේ;hambunath=හම්බුණත්;hamuwuna=හමුවුණා
thiyapan=තියපං;hadapan=හදපං;hadana=හදන;hadenawa=හැදෙනවා;heduna=හැදුණා;hedila=හැදිලා;kadila=කැඩිලා;kaduna=කැඩුණා;kadenawa=කැඩෙනවා;iwara,ivara=ඉවර;iwarai=ඉවරයි;iwarada=ඉවරද;iwarak=ඉවරක්;iwaruna=ඉවර වුණා;patan=පටන්;pataganna=පටන් ගන්න;nawathinna=නවතින්න;nathara=නතර;natharakaranna=නතර කරන්න;hondin=හොඳින්;hemin=හෙමින්;heen=හීන්;saddaya=සද්දය;sadde=සද්දේ;lesiyen=ලේසියෙන්;ayin,ain=අයින්;ekathu=එකතු;maru=මාරු;maruwa=මාරුව;maruwak=මාරුවක්;maru karanna=මාරු කරන්න;sampurna=සම්පූර්ණ;sampurnayen=සම්පූර්ණයෙන්;hadissi=හදිසි;hadissiyak=හදිස්සියක්;hadissiyi=හදිසියි;mulu=මුළු;mulumanin=මුළුමනින්;thani=තනි;thaniyama=තනියම;thaniyen=තනියෙන්;hariyatada=හරියටද;awashya=අවශ්‍ය;awashyai=අවශ්‍යයි;wadagath=වැදගත්;wedagath=වැදගත්;wishesha=විශේෂ;samanya=සාමාන්‍ය;samanyen=සාමාන්‍යයෙන්;danuma=දැනුම;kalaya=කාලය;kalayak=කාලයක්;kale=කාලේ;jiwithe=ජීවිතේ;jiwithaya=ජීවිතය;lokuma=ලොකුම;podima=පොඩිම;honda na=හොඳ නෑ;kelawenawa=කෙළවෙනවා;anawashya=අනවශ්‍ය
thamange=තමන්ගේ;thamanta=තමන්ට;thaman=තමන්;swamiya=ස්වාමියා;birinda=බිරිඳ;pawula=පවුල;pawule=පවුලේ;pawulata=පවුලට;kasade=කසාදේ;kasadayak=කසාදයක්;bandala=බැඳලා;bandinna=බඳින්න;uthsawaya=උත්සවය;magula=මඟුල;magulak=මඟුලක්;malagedara=මළගෙදර;upandinaya=උපන්දිනය;upandinayak=උපන්දිනයක්;thagga=තෑග්ග;thaggak=තෑග්ගක්;wahana=වාහන;wahanaya=වාහනය;wahanayak=වාහනයක්;wahane=වාහනේ;kaareka=කාර් එක;bas=බස්;kochchi=කෝච්චි;kochchiya=කෝච්චිය;guwanyanaya=ගුවන් යානය;paththara=පත්තර;yathura=යතුර;yathuru=යතුරු;dora=දොර;doraa=දොර;janela=ජනෙල්;meseya=මේසය;putuwa=පුටුව;andum=ඇඳුම්;anduma=ඇඳුම;sapaththu=සපත්තු;kaluwara=කළුවර;kalu=කළු;sudui=සුදුයි;nil=නිල්;kaha=කහ;kola=කොළ;watte=වත්තේ;watta=වත්ත;mal=මල්;gas=ගස්;gaha=ගහ;ballaa=බල්ලා;balla=බල්ලා;balala=බළලා;wassa=වැස්ස;wahinawa=වහිනවා;awwa=අව්ව;rasnei=රස්නෙයි;rasne=රස්නේ;seethalai=සීතලයි;seethala=සීතල;sulanga=සුළඟ;ira=ඉර;ahasa=අහස;muhuda=මුහුද;gindara=ගින්දර;
`
// verbs: spelling|Sinhala of the root before -nna; then the past (…ා), the past (…ේ) and "having done"
const VERBS = `
kara|කර|kara|කරා|kare|කරේ|karala|කරලා
ya|ය|giya|ගියා|giye|ගියේ|gihilla|ගිහිල්ලා
e|එ|awa|ආවා|awe|ආවේ|awilla|ඇවිල්ලා
de|දෙ|dunna|දුන්නා|dunne|දුන්නේ|dila|දීලා
ga|ග|gaththa|ගත්තා|gaththe|ගත්තේ|aran|අරන්
we|වෙ|wuna|වුණා|wune|වුණේ|wela|වෙලා
bala|බල|baluwa|බැලුවා|baluwe|බැලුවේ|balala|බලලා
kiya|කිය|kiwwa|කිව්වා|kiwwe|කිව්වේ|kiyala|කියලා
yawa|යව|yawwa|යැව්වා|yawwe|යැව්වේ|yawala|යවලා
ewa|එව|ewwa|එව්වා|ewwe|එව්වේ|ewala|එවලා
hada|හද|haduwa|හැදුවා|haduwe|හැදුවේ|hadala|හදලා
da|දා|damma|දැම්මා|damme|දැම්මේ|dala|දාලා
aha|අහ|ahuwa|ඇහුවා|ahuwe|ඇහුවේ|ahala|අහලා
liya|ලිය|liwwa|ලිව්වා|liwwe|ලිව්වේ|liyala|ලියලා
gaha|ගහ|gahuwa|ගැහුවා|gahuwe|ගැහුවේ|gahala|ගහලා
hitha|හිත|hithuwa|හිතුවා|hithuwe|හිතුවේ|hithala|හිතලා
hoya|හොය|hewwa|හෙව්වා|hewwe|හෙව්වේ|hoyala|හොයලා
tiya|තිය|tibba|තිබ්බා|tibbe|තිබ්බේ|tiyala|තියලා
ka|ක|kewa|කෑවා|kewe|කෑවේ|kaala|කාලා
bo|බො|biwwa|බිව්වා|biwwe|බිව්වේ|bila|බීලා
nidaga|නිදාග|nidagaththa|නිදාගත්තා|nidagaththe|නිදාගත්තේ|nidagena|නිදාගෙන
karaga|කරග|karagaththa|කරගත්තා|karagaththe|කරගත්තේ|karagena|කරගෙන
hadaga|හදාග|hadagaththa|හදාගත්තා|hadagaththe|හදාගත්තේ|hadagena|හදාගෙන
tiyaga|තියාග|tiyagaththa|තියාගත්තා|tiyagaththe|තියාගත්තේ|tiyagena|තියාගෙන
hoyaga|හොයාග|hoyagaththa|හොයාගත්තා|hoyagaththe|හොයාගත්තේ|hoyagena|හොයාගෙන
ahaga|අහග|ahagaththa|අහගත්තා|ahagaththe|අහගත්තේ|ahagena|අහගෙන
igenaga|ඉගෙනග|igenagaththa|ඉගෙනගත්තා|igenagaththe|ඉගෙනගත්තේ|igenagena|ඉගෙනගෙන
liyaga|ලියාග|liyagaththa|ලියාගත්තා|liyagaththe|ලියාගත්තේ|liyagena|ලියාගෙන
danaga|දැනග|danagaththa|දැනගත්තා|danagaththe|දැනගත්තේ|danagena|දැනගෙන
beraga|බේරාග|beragaththa|බේරාගත්තා|beragaththe|බේරාගත්තේ|beragena|බේරාගෙන
penna|පෙන්න|pennuwa|පෙන්නුවා|pennuwe|පෙන්නුවේ|pennala|පෙන්නලා
uganna|උගන්න|igannuwa|ඉගැන්නුවා|igannuwe|ඉගැන්නුවේ|ugannala|උගන්නලා
nawaththa|නවත්ත|nawaththuwa|නැවැත්තුවා|nawaththuwe|නැවැත්තුවේ|nawaththala|නවත්තලා
arabha|අරඹ|arambuwa|ඇරඹුවා|arambuwe|ඇරඹුවේ|arabala|අරඹලා
mara|මර|meruwa|මැරුවා|meruwe|මැරුවේ|marala|මරලා
mare|මැරෙ|maruna|මැරුණා|marune|මැරුණේ|marila|මැරිලා
duwa|දුව|diwwa|දිව්වා|diwwe|දිව්වේ|duwala|දුවලා
nagi|නගි|nagga|නැග්ගා|nagge|නැග්ගේ|nagala|නැගලා
bahi|බහි|bassa|බැස්සා|basse|බැස්සේ|bahala|බැහැලා
awidi|ඇවිදි|awidda|ඇවිද්දා|awidde|ඇවිද්දේ|awidala|ඇවිදලා
there|තේරෙ|theruna|තේරුණා|therune|තේරුණේ|therila|තේරිලා
thora|තෝර|theruwa|තේරුවා|theruwe|තේරුවේ|thorala|තෝරලා
labe|ලැබෙ|labuna|ලැබුණා|labune|ලැබුණේ|labila|ලැබිලා
ahuwe|අහුවෙ|ahuwuna|අහුවුණා|ahuwune|අහුවුණේ|ahuwela|අහුවෙලා
hambawe|හම්බවෙ|hambawuna|හම්බවුණා|hambawune|හම්බවුණේ|hambawela|හම්බවෙලා
hamuwe|හමුවෙ|hamuwuna|හමුවුණා|hamuwune|හමුවුණේ|hamuwela|හමුවෙලා
geniya|ගෙනිය|genichcha|ගෙනිච්චා|genichche|ගෙනිච්චේ|genihilla|ගෙනිහිල්ලා
wikuna|විකුණ|wikka|වික්කා|wikke|වික්කේ|wikunala|විකුණලා
gewa|ගෙව|gewwa|ගෙව්වා|gewwe|ගෙව්වේ|gewala|ගෙවලා
hooda|හෝද|heduwa|හේදුවා|heduwe|හේදුවේ|hodala|හෝදලා
uya|උය|iwwa|ඉව්වා|iwwe|ඉව්වේ|uyala|උයලා
kapa|කප|kapuwa|කැපුවා|kapuwe|කැපුවේ|kapala|කපලා
adi|අඳි|anda|ඇන්දා|ande|ඇන්දේ|adala|ඇඳලා
anda|අඬ|anduwa|ඇඬුවා|anduwe|ඇඬුවේ|andala|අඬලා
alla|අල්ල|alluwa|ඇල්ලුවා|alluwe|ඇල්ලුවේ|allala|අල්ලලා
illa|ඉල්ල|illuwa|ඉල්ලුවා|illuwe|ඉල්ලුවේ|illala|ඉල්ලලා
waradi|වරදි|waraduna|වැරදුණා|waradune|වැරදුණේ|waradila|වැරදිලා
beda|බෙද|beduwa|බෙදුවා|beduwe|බෙදුවේ|bedala|බෙදලා
kiyawa|කියව|kiyewwa|කියෙව්වා|kiyewwe|කියෙව්වේ|kiyawala|කියවලා
padi|පදි|paddaa|පැද්දා|padde|පැද්දේ|padala|පැදලා
ride|රිදෙ|riduna|රිදුණා|ridune|රිදුණේ|ridila|රිදිලා
wada kara|වැඩ කර|wadakala|වැඩ කළා|wadakale|වැඩ කළේ|wadakarala|වැඩ කරලා
hinawe|හිනාවෙ|hinawuna|හිනාවුණා|hinawune|හිනාවුණේ|hinawela|හිනාවෙලා
naa|නා|nawaa|නෑවා|nawe|නෑවේ|nala|නාලා
negiti|නැගිටි|negitta|නැගිට්ටා|negitte|නැගිට්ටේ|negitala|නැගිටලා
ari|අරි|ariya|ඇරියා|ariye|ඇරියේ|arala|ඇරලා
waha|වහ|wahuwa|වැහුවා|wahuwe|වැහුවේ|wahala|වහලා
kada|කඩ|kaduwa|කැඩුවා|kaduwe|කැඩුවේ|kadala|කඩලා
daka|දක|dakka|දැක්කා|dakke|දැක්කේ|dakala|දැකලා
huru|හුරු|huruwuna|හුරුවුණා|huruwune|හුරුවුණේ|huruwela|හුරුවෙලා
pala|පල|paluwa|පැලුවා|paluwe|පැලුවේ|palala|පලලා
pera|පෙර|peruwa|පෙරුවා|peruwe|පෙරුවේ|perala|පෙරලා
kawa|කව|kawwa|කැව්වා|kawwe|කැව්වේ|kawala|කවලා
powa|පොව|pewwa|පෙව්වා|pewwe|පෙව්වේ|powala|පොවලා
sellam|සෙල්ලම්|sellamkala|සෙල්ලම් කළා|sellamkale|සෙල්ලම් කළේ|sellamkarala|සෙල්ලම් කරලා
karawa|කරව|karewwa|කෙරෙව්වා|karewwe|කෙරෙව්වේ|karawala|කරවලා
gannawa|ගන්නව|gennuwa|ගැන්නුවා|gennuwe|ගැන්නුවේ|gannawala|ගන්නවලා
marukara|මාරු කර|marukala|මාරු කළා|marukale|මාරු කළේ|marukarala|මාරු කරලා
ayinkara|අයින් කර|ayinkala|අයින් කළා|ayinkale|අයින් කළේ|ayinkarala|අයින් කරලා
kathakara|කතා කර|kathakala|කතා කළා|kathakale|කතා කළේ|kathakarala|කතා කරලා
udawkara|උදව් කර|udawkala|උදව් කළා|udawkale|උදව් කළේ|udawkarala|උදව් කරලා
patanga|පටන් ග|patangaththa|පටන් ගත්තා|patangaththe|පටන් ගත්තේ|patanaran|පටන් අරන්
ekathukara|එකතු කර|ekathukala|එකතු කළා|ekathukale|එකතු කළේ|ekathukarala|එකතු කරලා
isthuthikara|ස්තූති කර|isthuthikala|ස්තූති කළා|isthuthikale|ස්තූති කළේ|isthuthikarala|ස්තූති කරලා
iwarakara|ඉවර කර|iwarakala|ඉවර කළා|iwarakale|ඉවර කළේ|iwarakarala|ඉවර කරලා
amathakawe|අමතක වෙ|amathakawuna|අමතක වුණා|amathakawune|අමතක වුණේ|amathakawela|අමතක වෙලා
parakkuwe|පරක්කු වෙ|parakkuwuna|පරක්කු වුණා|parakkuwune|පරක්කු වුණේ|parakkuwela|පරක්කු වෙලා
`
const END = [['nna', 'න්න'], ['nne', 'න්නේ'], ['nawa', 'නවා'], ['nawada', 'නවද'], ['nneda', 'න්නෙද'], ['nnada', 'න්නද'], ['nnam', 'න්නම්'], ['mu', 'මු'], ['muda', 'මුද'], ['na', 'න'], ['nakota', 'නකොට'], ['nakan', 'නකන්'], ['nakam', 'නකම්'], ['ddi', 'ද්දි'], ['nnath', 'න්නත්'], ['nnako', 'න්නකෝ'], ['nda', 'න්න'], ['nawanam', 'නවා නම්'], ['nawane', 'නවනේ'], ['nnema', 'න්නෙම'], ['nnepa', 'න්න එපා'], ['nnaba', 'න්න බෑ'], ['nnone', 'න්න ඕනේ'], ['wi', 'යි'], ['nna one', 'න්න ඕනේ']]
// nouns that take -ta, -ge, -th, -da, -yi
const NOUNS = `
kade|කඩේ;gama|ගම;rata|රට;ratawal|රටවල්;wahanaya|වාහනය;paasala|පාසල;panthiya|පන්තිය;guruwaraya|ගුරුවරයා;amma|අම්මා;thaththa|තාත්තා;ayya|අයියා;akka|අක්කා;malli|මල්ලි;nangi|නංගි;putha|පුතා;duwa|දුව;yaluwa|යාළුවා;boss|බොස්;sir|සර්;miss|මිස්;miniha|මිනිහා;kella|කෙල්ල;kolla|කොල්ලා;lamaya|ළමයා;baba|බබා;patiya|පැටියා;raththaran|රත්තරන්;manika|මැණික;hora|හොරා;hadawatha|හදවත;asa|ඇස;asdeka|ඇස් දෙක;kakula|කකුල;kana|කන;nahaya|නහය;kata|කට;datha|දත;konde|කොණ්ඩේ;muna|මූණ;bella|බෙල්ල;pita|පිට;athadeka|අත් දෙක;le|ලේ;aarakshaka|ආරක්ෂක;ayithiya|අයිතිය;ayithikaraya|අයිතිකරු;kamkaru|කම්කරු;mudala|මුදල;mudal|මුදල්;naya|ණය;poliya|පොලිය;badda|බද්ද;ganana|ගණන;wiyadama|වියදම;labaya|ලාභය;paduwa|පාඩුව;welandama|වෙළඳාම;welenda|වෙළෙන්දා;ganudenukaraya|ගනුදෙනුකරු;aandhuwa|ආණ්ඩුව;polisiya|පොලිසිය;neethiya|නීතිය;usawiya|උසාවිය;wibagaya|විභාගය;wibage|විභාගේ;paadama|පාඩම;pantharaya|පන්තරය;panthi|පන්ති;viswavidyalaya|විශ්වවිද්‍යාලය;upadiya|උපාධිය;sahathikaya|සහතිකය;ayadumpatha|අයදුම්පත;bilpatha|බිල්පත;risitpatha|රිසිට්පත;kaduwa|කඩුව;pihiya|පිහිය;handa|හැන්ද;pingana|පිඟාන;koppaya|කෝප්පය;bothalaya|බෝතලය;pettiya|පෙට්ටිය;malla|මල්ල;baage|බෑගය;kudaya|කුඩය;oralosuwa|ඔරලෝසුව;kannadiya|කණ්ණාඩිය;kamisaya|කමිසය;kalisama|කලිසම;gauma|ගවුම;saariya|සාරිය;thoppiya|තොප්පිය;mudda|මුද්ද;maalaya|මාලය;kasikiliya|කැසිකිළිය;nanakamare|නාන කාමරේ;kussiya|කුස්සිය;salaya|සාලය;wahalaya|වහලය;biththiya|බිත්තිය;bima|බිම;thattuwa|තට්ටුව;paalama|පාලම;gaga|ගඟ;kanda|කන්ද;wela|වෙල;kalawa|කැලේ;gaha|ගහ;mala|මල;kolaya|කොළය;gediya|ගෙඩිය;bijaya|බීජය;hadisiya|හදිසිය;anathura|අනතුර;leda|ලෙඩ;behetha|බේත;dosthara|දොස්තර;hediya|හෙදිය;balapathraya|බලපත්‍රය;gamana|ගමන;gaman|ගමන්;sancharaya|සංචාරය;hotele|හෝටලේ;nawathana|නවාතැන;welawa|වෙලාව;dawasa|දවස;sathiya|සතිය;masaya|මාසය;kaalaya|කාලය;upandine|උපන්දිනේ;magula|මඟුල;pirith|පිරිත්;poya|පෝය;nathala|නත්තල;awurudda|අවුරුද්ද;keliya|ක්‍රීඩාව;sellama|සෙල්ලම;tharagaya|තරගය;kandayama|කණ්ඩායම;jayagrahanaya|ජයග්‍රහණය;natakaya|නාටකය;naluwa|නළුවා;niliya|නිළිය;gayakaya|ගායකයා;sangeethaya|සංගීතය;geethaya|ගීතය;kawiya|කවිය;kathawa|කතාව;puwatha|පුවත;pravurththi|ප්‍රවෘත්ති;panividaya|පණිවිඩය;panividayak|පණිවිඩයක්;uththaraya|උත්තරය;uththare|උත්තරේ;uththarayak|උත්තරයක්;prashnaya|ප්‍රශ්නය;gataluwa|ගැටලුව;gataluwak|ගැටලුවක්;hethuwa|හේතුව;adahasa|අදහස;yojanawa|යෝජනාව;thiranaya|තීරණය;thiranayak|තීරණයක්;salasma|සැලැස්ම;arambhaya|ආරම්භය;awasanaya|අවසානය;prathipalaya|ප්‍රතිඵලය;wenasa|වෙනස;waradda|වැරැද්ද;waraddak|වැරැද්දක්;warada|වරද;hondakama|හොඳකම;karunawa|කරුණාව;samawa|සමාව;aadaraya|ආදරය;wishwasaya|විශ්වාසය;poronduwa|පොරොන්දුව;poronduwak|පොරොන්දුවක්;rahasa|රහස;rahasak|රහසක්;heenaya|හීනය;heenayak|හීනයක්;jayak|ජයක්;asirwadaya|ආශිර්වාදය;pinak|පිනක්;pawak|පවක්;aagama|ආගම;iskolaya|ඉස්කෝලය;karyalaya|කාර්යාලය;kanthoruwa|කන්තෝරුව;kanthoruwe|කන්තෝරුවේ;kamhala|කම්හල;gabadawa|ගබඩාව;salaka|සැලකිල්ල;sewaya|සේවය;sewakaya|සේවකයා;hamudawa|හමුදාව;waththa|වත්ත;idama|ඉඩම;ida|ඉඩ;iddak|ඉඩක්;kuliya|කුලිය;kuli|කුලී;gewal|ගෙවල්;pradeshaya|ප්‍රදේශය;parisaraya|පරිසරය;kalagunaya|කාලගුණය
`

const EN = new Set(`a an the i you he she it we they him her us them my your his its our their this that these those is am are was were be been being do does did done have has had will would can could should may might must not no yes ok okay and or but if so because when where what who why how which than then there here to of in on at for from with about by as into over after before up down out off again more most some any all every very too just only now today tomorrow yesterday morning night day days week weeks month months year years time hour hours minute minutes good bad new old big small long please thanks thank sorry hello hi hey dear sir madam boss work working job office salary money pay paid payment price bank send sent give get got take make made go going gone come coming came see look call called phone number message messages email mail photo photos video videos file link car bus taxi bike house home room food water hospital doctor school class company meeting leave visa passport ticket flight airport contract problem problems help need want know think say said tell told ask asked wait late early ready finish finished start stop open close buy sell order free cheap love like happy friend friends brother sister mother father family woman people address place city country right left first last next same other another busy update whatsapp facebook google online offline app website password account card cash bill total half full monday tuesday wednesday thursday friday saturday sunday january february march april june july august september october november december dinner lunch breakfast tonight evening afternoon birthday party gift road street station police team group project report plan date sign form copy print laptop computer internet wifi signal battery charge charger screen game music movie film ticket hotel booking book books paper document documents letter business customer customers manager driver engineer teacher student students exam results result test medicine blood pain sick well better best worse great nice beautiful cool hot cold warm fast slow easy hard difficult important possible maybe sure really always never sometimes often still already yet soon later ago between under near far behind front inside outside around both few many much lot lots one two three four five six seven eight nine ten hundred thousand million dollar dollars dirham rupees euro percent size color colour red blue green black white yellow big show shows find found keep kept put bring brought meet met talk talked speak spoke read write wrote learn play playing sleep eat drink drive walk run live life world news story idea reason question answer deal offer discount delivery delivered shipping stock shop store market item items product products quality sample service services support team member members admin user users login logout profile status story post share follow comment subscribe channel page site server code bug error fix release version download upload install send save delete edit search setting settings button menu list note notes who's i'm don't can't it's you're we're they're didn't doesn't won't isn't that's what's let's lets regards mr mrs miss ms hope wish congratulations welcome bye goodbye god bless christmas eve`.split(' '))

// English words that are Sinhala more often when the message is Sinhala
const BOTH = new Set(['one', 'me', 'ape', 'eka', 'man', 'an', 'hari', 'mama'])
let words = null, near = null
const vowels = /[aeiou]/
/** All ways to leave out letters inside a word: karanna -> krnna, karnna, kranna ... */
function shorter(w) {
  const at = []
  for (let i = 1; i < w.length - 1; i++) if (vowels.test(w[i])) at.push(i)
  if (!at.length || at.length > 6) return []
  const out = []
  for (let m = 1; m < 1 << at.length; m++) { const cut = new Set(at.filter((_, i) => m >> i & 1)); out.push([...w].filter((_, i) => !cut.has(i)).join('')) }
  return out.sort((a, b) => b.length - a.length)
}
/** One spelling for sounds that people write in two ways. */
export const same = (w) => w.toLowerCase().replace(/v/g, 'w').replace(/th/g, 't').replace(/dh/g, 'd').replace(/bh(?=.)/g, 'b').replace(/sh/g, 's').replace(/ph/g, 'p').replace(/aa+/g, 'a').replace(/ae/g, 'e').replace(/ee+/g, 'i').replace(/ii+/g, 'i').replace(/oo+/g, 'o').replace(/uu+/g, 'u').replace(/(.)\1{2,}/g, '$1$1')

function build() {
  words = new Map(); near = new Map()
  const put = (k, v) => { k = k.trim(); if (k && !k.includes(' ') && !words.has(k)) words.set(k, v) }
  for (const x of PLAIN.replace(/\n/g, ';').split(';')) { const [k, v] = x.split('='); if (v) for (const y of k.split(',')) put(y, v.trim()) }
  for (const l of VERBS.trim().split('\n')) {
    const [r, s, a, as, e, es, p, ps] = l.split('|')
    for (const [x, y] of END) put(r + x, s + y)
    put(a, as); put(a + 'da', as.replace(/ා$/, '') + (/ා$/.test(as) ? 'ාද' : 'ද')); put(a + 'th', as.replace(/ා$/, '') + 'ත්'); put(a + 'ma', as.replace(/ා$/, '') + 'ම'); put(a + 'ne', as + 'නේ')
    put(e, es); put(e + 'da', es.replace(/ේ$/, 'ෙ') + 'ද'); put(e + 'na', es + ' නෑ')
    put(p, ps); put(p + 'da', ps.replace(/ා$/, '') + 'ද'); put(p + 'ne', ps + 'නේ'); put(p + 'th', ps.replace(/ා$/, '') + 'ත්')
  }
  for (const x of NOUNS.replace(/\n/g, ';').split(';')) {
    const [k, v] = x.split('|')
    if (!v) continue
    put(k, v)
    if (/්$/.test(v)) { put(k + 'ta', v + 'ට'); put(k + 'da', v + 'ද'); continue }
    for (const [a, b] of [['ta', 'ට'], ['ge', 'ගේ'], ['th', 'ත්'], ['da', 'ද'], ['i', 'යි'], ['ne', 'නේ']]) put(k + a, v + b)
  }
  const add = (k, v) => { if (k.length > 1 && !words.has(k) && !near.has(k) && !EN.has(k)) near.set(k, v) }
  const all = [...words]
  for (const [k, v] of all) add(same(k), v)
  for (const [k, v] of all) for (const s of shorter(same(k))) if (s.length > 2) add(s, v)
  for (const [k, v] of all) { const s = same(k).replace(/([^aeiou])\1/g, '$1'); if (s.length > 2) add(s, v) }
  for (const [k, v] of all) { const s = same(k), f = [s, ...shorter(s)].map((x) => x.replace(/[aeiou]$/, '')); for (const x of f) if (x.length > 2) add(x, v) }
}
export const count = () => { if (!words) build(); return [words.size, near.size] }
export const isEnglish = (w) => EN.has(w)
export const isBoth = (w) => BOTH.has(w) && EN.has(w)
/** The Sinhala of one word, or ''. [sure] = only spellings that stand in the list. */
export function sinhala(w, sure = false) {
  if (!words) build()
  w = w.toLowerCase()
  if (EN.has(w) && !BOTH.has(w)) return ''
  return words.get(w) || (sure ? '' : near.get(w) || words.get(same(w)) || near.get(same(w)) || '')
}
