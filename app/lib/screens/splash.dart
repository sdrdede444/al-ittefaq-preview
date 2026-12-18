import "dart:math";

import "package:flutter/material.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../theme.dart";
import "../widgets.dart";

class _Surah {
  const _Surah(this.nameUr, this.arabic, this.urdu, this.citeUr, this.nameEn,
      this.english, this.citeEn);
  final String nameUr, arabic, urdu, citeUr, nameEn, english, citeEn;
}

/// Themed verses first in every cycle (business blessing, honest trade,
/// halal earning, gratitude, mercy, workers' rights, charity, patience,
/// trust in Allah's provision), then the short surahs. Within each group
/// the order is shuffled per device; nothing repeats until the whole
/// cycle has shown once.
const _themedVerses = <_Surah>[
  _Surah("سورۃ الرحمٰن","فَبِأَيِّ آلَاءِ رَبِّكُمَا تُكَذِّبَانِ","پس تم اپنے رب کی کون کون سی نعمتوں کو جھٹلاؤ گے؟","سورۃ الرحمٰن، آیت 13","Surah Ar-Rahman","So which of the favours of your Lord will you both deny?","Surah Ar-Rahman, verse 13"),
  _Surah("سورۃ المطففین","وَيْلٌ لِّلْمُطَفِّفِينَ ۝ الَّذِينَ إِذَا اكْتَالُوا عَلَى النَّاسِ يَسْتَوْفُونَ ۝ وَإِذَا كَالُوهُمْ أَو وَّزَنُوهُمْ يُخْسِرُونَ","ناپ تول میں کمی کرنے والوں کے لیے خرابی ہے، جو لوگوں سے ناپ کر لیں تو پورا لیتے ہیں، اور جب انہیں ناپ کر یا تول کر دیں تو کم دیتے ہیں۔","سورۃ المطففین، آیات 1 تا 3","Surah Al-Mutaffifin","Woe to those who give less in measure: who take full measure from people, but give less when they measure or weigh for them.","Surah Al-Mutaffifin, verses 1-3"),
  _Surah("سورۃ ہود","وَيَا قَوْمِ أَوْفُوا الْمِكْيَالَ وَالْمِيزَانَ بِالْقِسْطِ ۖ وَلَا تَبْخَسُوا النَّاسَ أَشْيَاءَهُمْ وَلَا تَعْثَوْا فِي الْأَرْضِ مُفْسِدِينَ","اور اے میری قوم! ناپ اور تول انصاف کے ساتھ پورا کرو، لوگوں کو ان کی چیزیں کم نہ دو، اور زمین میں فساد پھیلاتے نہ پھرو۔","سورۃ ہود، آیت 85","Surah Hud","O my people, give full measure and weight in justice, do not deprive people of their things, and do not spread corruption in the land.","Surah Hud, verse 85"),
  _Surah("سورۃ الإسراء","وَأَوْفُوا الْكَيْلَ إِذَا كِلْتُمْ وَزِنُوا بِالْقِسْطَاسِ الْمُسْتَقِيمِ ۚ ذَٰلِكَ خَيْرٌ وَأَحْسَنُ تَأْوِيلًا","اور جب ناپو تو ناپ پورا کرو، اور سیدھی ترازو سے تولو۔ یہ بہتر ہے اور انجام کے لحاظ سے بھی اچھا ہے۔","سورۃ الإسراء، آیت 35","Surah Al-Isra","Give full measure when you measure, and weigh with a straight balance. That is better and fairer in outcome.","Surah Al-Isra, verse 35"),
  _Surah("سورۃ الرحمٰن","وَأَقِيمُوا الْوَزْنَ بِالْقِسْطِ وَلَا تُخْسِرُوا الْمِيزَانَ","اور تول انصاف کے ساتھ قائم کرو اور ترازو میں کمی نہ کرو۔","سورۃ الرحمٰن، آیت 9","Surah Ar-Rahman","Establish weight in justice and do not make the balance deficient.","Surah Ar-Rahman, verse 9"),
  _Surah("سورۃ البقرۃ","يَا أَيُّهَا الَّذِينَ آمَنُوا كُلُوا مِن طَيِّبَاتِ مَا رَزَقْنَاكُمْ وَاشْكُرُوا لِلَّهِ إِن كُنتُمْ إِيَّاهُ تَعْبُدُونَ","اے ایمان والو! ہم نے جو پاکیزہ رزق تمہیں دیا ہے اس میں سے کھاؤ اور اللہ کا شکر کرو، اگر تم اسی کی عبادت کرتے ہو۔","سورۃ البقرۃ، آیت 172","Surah Al-Baqarah","O believers, eat of the pure things We have provided you and thank Allah, if it is Him you worship.","Surah Al-Baqarah, verse 172"),
  _Surah("سورۃ البقرۃ","وَأَحَلَّ اللَّهُ الْبَيْعَ وَحَرَّمَ الرِّبَا","اور اللہ نے تجارت کو حلال کیا ہے اور سود کو حرام کیا ہے۔","سورۃ البقرۃ، آیت 275 کا حصہ","Surah Al-Baqarah","Allah has permitted trade and forbidden usury.","Surah Al-Baqarah, part of verse 275"),
  _Surah("سورۃ الجمعۃ","فَإِذَا قُضِيَتِ الصَّلَاةُ فَانتَشِرُوا فِي الْأَرْضِ وَابْتَغُوا مِن فَضْلِ اللَّهِ وَاذْكُرُوا اللَّهَ كَثِيرًا لَّعَلَّكُمْ تُفْلِحُونَ","پھر جب نماز پوری ہو جائے تو زمین میں پھیل جاؤ اور اللہ کا فضل تلاش کرو، اور اللہ کو بہت یاد کرو تاکہ تم کامیاب ہو۔","سورۃ الجمعۃ، آیت 10","Surah Al-Jumuah","When the prayer is finished, spread through the land and seek Allah's bounty, and remember Allah much, so you may succeed.","Surah Al-Jumuah, verse 10"),
  _Surah("سورۃ ابراہیم","لَئِن شَكَرْتُمْ لَأَزِيدَنَّكُمْ ۖ وَلَئِن كَفَرْتُمْ إِنَّ عَذَابِي لَشَدِيدٌ","اگر تم شکر کرو گے تو میں تمہیں اور زیادہ دوں گا، اور اگر ناشکری کرو گے تو میرا عذاب سخت ہے۔","سورۃ ابراہیم، آیت 7 کا حصہ","Surah Ibrahim","If you are grateful, I will surely increase you; but if you deny, My punishment is severe.","Surah Ibrahim, part of verse 7"),
  _Surah("سورۃ النحل","فَكُلُوا مِمَّا رَزَقَكُمُ اللَّهُ حَلَالًا طَيِّبًا ۖ وَاشْكُرُوا نِعْمَتَ اللَّهِ إِن كُنتُمْ إِيَّاهُ تَعْبُدُونَ","پس اللہ نے جو رزق تمہیں دیا ہے اس میں سے حلال پاکیزہ کھاؤ، اور اللہ کی نعمت کا شکر کرو، اگر تم اسی کی عبادت کرتے ہو۔","سورۃ النحل، آیت 114","Surah An-Nahl","Eat of what Allah has provided you, lawful and pure, and thank Allah for His favour, if it is Him you worship.","Surah An-Nahl, verse 114"),
  _Surah("سورۃ البقرۃ","وَأَحْسِنُوا ۛ إِنَّ اللَّهَ يُحِبُّ الْمُحْسِنِينَ","اور بھلائی کرو، بے شک اللہ بھلائی کرنے والوں سے محبت کرتا ہے۔","سورۃ البقرۃ، آیت 195 کا حصہ","Surah Al-Baqarah","Do good; indeed Allah loves those who do good.","Surah Al-Baqarah, part of verse 195"),
  _Surah("سورۃ آل عمران","فَبِمَا رَحْمَةٍ مِّنَ اللَّهِ لِنتَ لَهُمْ ۖ وَلَوْ كُنتَ فَظًّا غَلِيظَ الْقَلْبِ لَانفَضُّوا مِنْ حَوْلِكَ","پس اللہ کی رحمت سے آپ ان کے لیے نرم ہو گئے، اور اگر آپ سخت مزاج اور سخت دل ہوتے تو یہ آپ کے پاس سے منتشر ہو جاتے۔","سورۃ آل عمران، آیت 159 کا حصہ","Surah Aal-e-Imran","By Allah's mercy you were gentle with them; had you been harsh and hard-hearted, they would have dispersed from around you.","Surah Aal-e-Imran, part of verse 159"),
  _Surah("سورۃ الأنبیاء","وَمَا أَرْسَلْنَاكَ إِلَّا رَحْمَةً لِّلْعَالَمِينَ","اور ہم نے آپ کو تمام جہانوں کے لیے رحمت بنا کر ہی بھیجا ہے۔","سورۃ الأنبیاء، آیت 107","Surah Al-Anbiya","We sent you only as a mercy to the worlds.","Surah Al-Anbiya, verse 107"),
  _Surah("سورۃ الطلاق","فَإِنْ أَرْضَعْنَ لَكُمْ فَآتُوهُنَّ أُجُورَهُنَّ ۖ وَأْتَمِرُوا بَيْنَكُم بِمَعْرُوفٍ","پھر اگر وہ تمہارے لیے دودھ پلائیں تو انہیں ان کی اجرت دو، اور آپس میں بھلائی کے ساتھ مشورہ کرو۔","سورۃ الطلاق، آیت 6 کا حصہ","Surah At-Talaq","If they nurse for you, give them their wages, and consult among yourselves in kindness.","Surah At-Talaq, part of verse 6"),
  _Surah("سورۃ القصص","قَالَتْ إِحْدَاهُمَا يَا أَبَتِ اسْتَأْجِرْهُ ۖ إِنَّ خَيْرَ مَنِ اسْتَأْجَرْتَ الْقَوِيُّ الْأَمِينُ","ان میں سے ایک نے کہا: ابا جان! انہیں اجرت پر رکھ لیجیے، بے شک بہترین آدمی جسے آپ اجرت پر رکھیں وہ ہے جو طاقتور اور امانت دار ہو۔","سورۃ القصص، آیت 26","Surah Al-Qasas","One of them said: Father, hire him; the best you can hire is the strong, the trustworthy.","Surah Al-Qasas, verse 26"),
  _Surah("سورۃ النحل","إِنَّ اللَّهَ يَأْمُرُ بِالْعَدْلِ وَالْإِحْسَانِ وَإِيتَاءِ ذِي الْقُرْبَىٰ وَيَنْهَىٰ عَنِ الْفَحْشَاءِ وَالْمُنكَرِ وَالْبَغْيِ ۚ يَعِظُكُمْ لَعَلَّكُمْ تَذَكَّرُونَ","بے شک اللہ عدل، بھلائی اور قرابت داروں کو دینے کا حکم دیتا ہے، اور بے حیائی، برائی اور سرکشی سے منع کرتا ہے۔ وہ تمہیں نصیحت کرتا ہے تاکہ تم یاد رکھو۔","سورۃ النحل، آیت 90","Surah An-Nahl","Allah commands justice, excellence and giving to relatives, and forbids indecency, wrong and transgression. He admonishes you so you may remember.","Surah An-Nahl, verse 90"),
  _Surah("سورۃ البقرۃ","مَّثَلُ الَّذِينَ يُنفِقُونَ أَمْوَالَهُمْ فِي سَبِيلِ اللَّهِ كَمَثَلِ حَبَّةٍ أَنبَتَتْ سَبْعَ سَنَابِلَ فِي كُلِّ سُنبُلَةٍ مِّائَةُ حَبَّةٍ","جو لوگ اپنے مال اللہ کی راہ میں خرچ کرتے ہیں ان کی مثال اس دانے کی سی ہے جس سے سات بالیاں نکلیں، ہر بالی میں سو دانے ہوں۔","سورۃ البقرۃ، آیت 261 کا حصہ","Surah Al-Baqarah","Those who spend their wealth in Allah's way are like a grain that grows seven ears, each ear a hundred grains.","Surah Al-Baqarah, part of verse 261"),
  _Surah("سورۃ البقرۃ","الَّذِينَ يُنفِقُونَ أَمْوَالَهُم بِاللَّيْلِ وَالنَّهَارِ سِرًّا وَعَلَانِيَةً فَلَهُمْ أَجْرُهُمْ عِندَ رَبِّهِمْ ۖ وَلَا خَوْفٌ عَلَيْهِمْ وَلَا هُمْ يَحْزَنُونَ","جو لوگ اپنے مال رات اور دن، چھپ کر اور ظاہر کر کے خرچ کرتے ہیں، ان کا اجر ان کے رب کے پاس ہے، نہ انہیں خوف ہوگا اور نہ وہ غمگین ہوں گے۔","سورۃ البقرۃ، آیت 274","Surah Al-Baqarah","Those who spend their wealth by night and day, secretly and openly, have their reward with their Lord; no fear upon them, nor shall they grieve.","Surah Al-Baqarah, verse 274"),
  _Surah("سورۃ الطلاق","وَمَن يَتَّقِ اللَّهَ يَجْعَل لَّهُ مَخْرَجًا ۝ وَيَرْزُقْهُ مِنْ حَيْثُ لَا يَحْتَسِبُ ۚ وَمَن يَتَوَكَّلْ عَلَى اللَّهِ فَهُوَ حَسْبُهُ","اور جو اللہ سے ڈرتا ہے، اللہ اس کے لیے نکلنے کا راستہ بنا دیتا ہے اور اسے وہاں سے رزق دیتا ہے جہاں سے اسے گمان بھی نہیں ہوتا۔ اور جو اللہ پر بھروسا کرے، وہ اس کے لیے کافی ہے۔","سورۃ الطلاق، آیات 2 تا 3 کا حصہ","Surah At-Talaq","Whoever is mindful of Allah, He makes a way out for him and provides for him from where he does not expect. Whoever relies on Allah, He is enough for him.","Surah At-Talaq, part of verses 2-3"),
  _Surah("سورۃ ہود","وَمَا مِن دَآبَّةٍ فِي الْأَرْضِ إِلَّا عَلَى اللَّهِ رِزْقُهَا","اور زمین میں کوئی چلنے والا نہیں مگر اس کا رزق اللہ کے ذمے ہے۔","سورۃ ہود، آیت 6 کا حصہ","Surah Hud","There is no creature on earth but its provision is upon Allah.","Surah Hud, part of verse 6"),
];

const _shortSurahs = <_Surah>[
  _Surah("سورۃ الفاتحہ","الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ الرَّحْمَٰنِ الرَّحِيمِ ۝ مَالِكِ يَوْمِ الدِّينِ ۝ إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ ۝ اهْدِنَا الصِّرَاطَ الْمُسْتَقِيمَ ۝ صِرَاطَ الَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ الْمَغْضُوبِ عَلَيْهِمْ وَلَا الضَّالِّينَ","تمام تعریفیں اللہ کے لیے ہیں جو تمام جہانوں کا رب ہے، نہایت مہربان، رحم والا، جزا کے دن کا مالک۔ ہم تیری ہی عبادت کرتے ہیں اور تجھی سے مدد مانگتے ہیں۔ ہمیں سیدھا راستہ دکھا، ان لوگوں کا راستہ جن پر تو نے انعام کیا، نہ ان کا جن پر غضب ہوا اور نہ گمراہوں کا۔","سورۃ الفاتحہ","Surah Al-Fatiha","All praise is for Allah, Lord of the worlds, the Most Merciful, Master of the Day of Judgement. You alone we worship and You alone we ask for help. Guide us on the straight path, the path of those You blessed, not of those who earned anger nor of those who went astray.","Surah Al-Fatiha"),
  _Surah("سورۃ الکوثر","إِنَّا أَعْطَيْنَاكَ الْكَوْثَرَ ۝ فَصَلِّ لِرَبِّكَ وَانْحَرْ ۝ إِنَّ شَانِئَكَ هُوَ الْأَبْتَرُ","بے شک ہم نے آپ کو کوثر عطا کی۔ پس آپ اپنے رب کے لیے نماز پڑھیں اور قربانی کریں۔ بے شک آپ کا دشمن ہی بے نام و نشان ہے۔","سورۃ الکوثر","Surah Al-Kawthar","Indeed, We have granted you Al-Kawthar. So pray to your Lord and sacrifice. Indeed, your enemy is the one cut off.","Surah Al-Kawthar"),
  _Surah("سورۃ العصر","وَالْعَصْرِ ۝ إِنَّ الْإِنسَانَ لَفِي خُسْرٍ ۝ إِلَّا الَّذِينَ آمَنُوا وَعَمِلُوا الصَّالِحَاتِ وَتَوَاصَوْا بِالْحَقِّ وَتَوَاصَوْا بِالصَّبْرِ","زمانے کی قسم! بے شک انسان خسارے میں ہے، سوائے ان لوگوں کے جو ایمان لائے، نیک عمل کیے، حق کی تلقین کی اور صبر کی تلقین کی۔","سورۃ العصر","Surah Al-Asr","By time, indeed mankind is in loss — except those who believe, do righteous deeds, urge one another to the truth, and urge one another to patience.","Surah Al-Asr"),
  _Surah("سورۃ الإخلاص","قُلْ هُوَ اللَّهُ أَحَدٌ ۝ اللَّهُ الصَّمَدُ ۝ لَمْ يَلِدْ وَلَمْ يُولَدْ ۝ وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ","کہہ دیجیے: وہ اللہ ایک ہے۔ اللہ بے نیاز ہے۔ نہ اس کی کوئی اولاد ہے اور نہ وہ کسی کی اولاد ہے۔ اور کوئی اس کا ہمسر نہیں۔","سورۃ الإخلاص","Surah Al-Ikhlas","Say: He is Allah, the One. Allah, the Eternal Refuge. He neither begets nor is born, nor is there anything like Him.","Surah Al-Ikhlas"),
  _Surah("سورۃ النصر","إِذَا جَاءَ نَصْرُ اللَّهِ وَالْفَتْحُ ۝ وَرَأَيْتَ النَّاسَ يَدْخُلُونَ فِي دِينِ اللَّهِ أَفْوَاجًا ۝ فَسَبِّحْ بِحَمْدِ رَبِّكَ وَاسْتَغْفِرْهُ ۚ إِنَّهُ كَانَ تَوَّابًا","جب اللہ کی مدد اور فتح آ جائے، اور آپ لوگوں کو دیکھیں کہ وہ اللہ کے دین میں فوج در فوج داخل ہو رہے ہیں، تو اپنے رب کی حمد کے ساتھ تسبیح کریں اور اس سے مغفرت مانگیں۔ بے شک وہ بہت توبہ قبول کرنے والا ہے۔","سورۃ النصر","Surah An-Nasr","When Allah's help and victory come, and you see people entering Allah's religion in crowds, then glorify your Lord with praise and seek His forgiveness. Indeed, He is Most Accepting of repentance.","Surah An-Nasr"),
  _Surah("سورۃ الفلق","قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ ۝ مِن شَرِّ مَا خَلَقَ ۝ وَمِن شَرِّ غَاسِقٍ إِذَا وَقَبَ ۝ وَمِن شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ ۝ وَمِن شَرِّ حَاسِدٍ إِذَا حَسَدَ","کہہ دیجیے: میں صبح کے رب کی پناہ مانگتا ہوں، ہر اس چیز کے شر سے جو اس نے پیدا کی، اور اندھیری رات کے شر سے جب وہ چھا جائے، اور گرہوں میں پھونکنے والیوں کے شر سے، اور حسد کرنے والے کے شر سے جب وہ حسد کرے۔","سورۃ الفلق","Surah Al-Falaq","Say: I seek refuge in the Lord of the daybreak, from the evil of what He created, from the evil of darkness when it settles, from the evil of those who blow on knots, and from the evil of the envier when he envies.","Surah Al-Falaq"),
  _Surah("سورۃ الناس","قُلْ أَعُوذُ بِرَبِّ النَّاسِ ۝ مَلِكِ النَّاسِ ۝ إِلَٰهِ النَّاسِ ۝ مِن شَرِّ الْوَسْوَاسِ الْخَنَّاسِ ۝ الَّذِي يُوَسْوِسُ فِي صُدُورِ النَّاسِ ۝ مِنَ الْجِنَّةِ وَالنَّاسِ","کہہ دیجیے: میں لوگوں کے رب کی پناہ مانگتا ہوں، لوگوں کے بادشاہ کی، لوگوں کے معبود کی، وسوسہ ڈالنے والے کے شر سے جو پیچھے ہٹ جاتا ہے، جو لوگوں کے سینوں میں وسوسہ ڈالتا ہے، جنوں میں سے ہو یا انسانوں میں سے۔","سورۃ الناس","Surah An-Nas","Say: I seek refuge in the Lord of mankind, the King of mankind, the God of mankind, from the evil of the retreating whisperer who whispers into the chests of mankind, from among jinn and mankind.","Surah An-Nas"),
  _Surah("سورۃ المسد","تَبَّتْ يَدَا أَبِي لَهَبٍ وَتَبَّ ۝ مَا أَغْنَىٰ عَنْهُ مَالُهُ وَمَا كَسَبَ ۝ سَيَصْلَىٰ نَارًا ذَاتَ لَهَبٍ ۝ وَامْرَأَتُهُ حَمَّالَةَ الْحَطَبِ ۝ فِي جِيدِهَا حَبْلٌ مِّن مَّسَدٍ","ابو لہب کے دونوں ہاتھ ٹوٹ گئے اور وہ ہلاک ہوا۔ اس کا مال اور جو اس نے کمایا اس کے کچھ کام نہ آیا۔ وہ بھڑکتی آگ میں داخل ہوگا، اور اس کی بیوی بھی جو ایندھن اٹھانے والی ہے، اس کی گردن میں مونج کی رسی ہوگی۔","سورۃ المسد","Surah Al-Masad","Perish the hands of Abu Lahab, and perish he. His wealth and earnings did not avail him. He will enter a flaming fire, and his wife, the carrier of firewood, with a rope of palm fibre around her neck.","Surah Al-Masad"),
  _Surah("سورۃ الکافرون","قُلْ يَا أَيُّهَا الْكَافِرُونَ ۝ لَا أَعْبُدُ مَا تَعْبُدُونَ ۝ وَلَا أَنتُمْ عَابِدُونَ مَا أَعْبُدُ ۝ وَلَا أَنَا عَابِدٌ مَّا عَبَدتُّمْ ۝ وَلَا أَنتُمْ عَابِدُونَ مَا أَعْبُدُ ۝ لَكُمْ دِينُكُمْ وَلِيَ دِينِ","کہہ دیجیے: اے کافرو! میں ان کی عبادت نہیں کرتا جن کی تم عبادت کرتے ہو، اور نہ تم اس کی عبادت کرنے والے ہو جس کی میں عبادت کرتا ہوں، اور نہ میں ان کی عبادت کرنے والا ہوں جن کی تم نے عبادت کی، اور نہ تم اس کی عبادت کرنے والے ہو جس کی میں عبادت کرتا ہوں۔ تمہارے لیے تمہارا دین اور میرے لیے میرا دین۔","سورۃ الکافرون","Surah Al-Kafirun","Say: O disbelievers, I do not worship what you worship, nor do you worship what I worship. I will not worship what you have worshipped, nor will you worship what I worship. For you is your religion, and for me is mine.","Surah Al-Kafirun"),
  _Surah("سورۃ الماعون","أَرَأَيْتَ الَّذِي يُكَذِّبُ بِالدِّينِ ۝ فَذَٰلِكَ الَّذِي يَدُعُّ الْيَتِيمَ ۝ وَلَا يَحُضُّ عَلَىٰ طَعَامِ الْمِسْكِينِ ۝ فَوَيْلٌ لِّلْمُصَلِّينَ ۝ الَّذِينَ هُمْ عَن صَلَاتِهِمْ سَاهُونَ ۝ الَّذِينَ هُمْ يُرَاءُونَ ۝ وَيَمْنَعُونَ الْمَاعُونَ","کیا آپ نے اس شخص کو دیکھا جو جزا کو جھٹلاتا ہے؟ یہ وہ ہے جو یتیم کو دھکے دیتا ہے اور مسکین کو کھانا کھلانے کی ترغیب نہیں دیتا۔ پس ان نماز پڑھنے والوں کے لیے خرابی ہے جو اپنی نماز سے غافل ہیں، جو دکھاوا کرتے ہیں اور معمولی چیز بھی نہیں دیتے۔","سورۃ الماعون","Surah Al-Maun","Have you seen the one who denies the Judgement? That is the one who pushes away the orphan and does not urge feeding the poor. So woe to those who pray yet are heedless of their prayer, who show off and withhold simple help.","Surah Al-Maun"),
  _Surah("سورۃ قریش","لِإِيلَافِ قُرَيْشٍ ۝ إِيلَافِهِمْ رِحْلَةَ الشِّتَاءِ وَالصَّيْفِ ۝ فَلْيَعْبُدُوا رَبَّ هَٰذَا الْبَيْتِ ۝ الَّذِي أَطْعَمَهُم مِّن جُوعٍ وَآمَنَهُم مِّنْ خَوْفٍ","قریش کو مانوس کرنے کے سبب، سردی اور گرمی کے سفر میں انہیں مانوس کرنے کے سبب، پس انہیں چاہیے کہ اس گھر کے رب کی عبادت کریں، جس نے انہیں بھوک میں کھانا دیا اور خوف سے امن دیا۔","سورۃ قریش","Surah Quraysh","For the familiarity of Quraysh, their familiarity with the journeys of winter and summer — let them worship the Lord of this House, who fed them against hunger and secured them against fear.","Surah Quraysh"),
  _Surah("سورۃ الفیل","أَلَمْ تَرَ كَيْفَ فَعَلَ رَبُّكَ بِأَصْحَابِ الْفِيلِ ۝ أَلَمْ يَجْعَلْ كَيْدَهُمْ فِي تَضْلِيلٍ ۝ وَأَرْسَلَ عَلَيْهِمْ طَيْرًا أَبَابِيلَ ۝ تَرْمِيهِم بِحِجَارَةٍ مِّن سِجِّيلٍ ۝ فَجَعَلَهُمْ كَعَصْفٍ مَّأْكُولٍ","کیا آپ نے نہیں دیکھا کہ آپ کے رب نے ہاتھی والوں کے ساتھ کیا کیا؟ کیا اس نے ان کی چال کو بے کار نہیں کر دیا؟ اور ان پر جھنڈ کے جھنڈ پرندے بھیجے جو انہیں کنکر کے پتھر مارتے تھے، پھر انہیں کھائے ہوئے بھوسے کی طرح کر دیا۔","سورۃ الفیل","Surah Al-Fil","Have you not seen how your Lord dealt with the companions of the elephant? Did He not make their plot go astray, and send against them flocks of birds striking them with stones of baked clay, leaving them like eaten straw?","Surah Al-Fil"),
  _Surah("سورۃ الہمزہ","وَيْلٌ لِّكُلِّ هُمَزَةٍ لُّمَزَةٍ ۝ الَّذِي جَمَعَ مَالًا وَعَدَّدَهُ ۝ يَحْسَبُ أَنَّ مَالَهُ أَخْلَدَهُ ۝ كَلَّا ۖ لَيُنبَذَنَّ فِي الْحُطَمَةِ ۝ وَمَا أَدْرَاكَ مَا الْحُطَمَةُ ۝ نَارُ اللَّهِ الْمُوقَدَةُ ۝ الَّتِي تَطَّلِعُ عَلَى الْأَفْئِدَةِ ۝ إِنَّهَا عَلَيْهِم مُّؤْصَدَةٌ ۝ فِي عَمَدٍ مُّمَدَّدَةٍ","ہر طعنہ دینے والے اور عیب لگانے والے کے لیے خرابی ہے، جس نے مال جمع کیا اور اسے گن گن کر رکھا، سمجھتا ہے کہ اس کا مال اسے ہمیشہ رکھے گا۔ ہرگز نہیں! وہ ضرور حطمہ میں ڈالا جائے گا۔ اور آپ کیا جانیں حطمہ کیا ہے؟ اللہ کی بھڑکائی ہوئی آگ، جو دلوں تک جا پہنچتی ہے۔ بے شک وہ ان پر بند کر دی جائے گی، لمبے ستونوں میں۔","سورۃ الہمزہ","Surah Al-Humaza","Woe to every slanderer and backbiter who gathers wealth and counts it, thinking his wealth will make him immortal. No! He will be thrown into the Crusher. And what will make you know what the Crusher is? Allah's kindled fire that reaches the hearts, closed over them in extended columns.","Surah Al-Humaza"),
  _Surah("سورۃ التکاثر","أَلْهَاكُمُ التَّكَاثُرُ ۝ حَتَّىٰ زُرْتُمُ الْمَقَابِرَ ۝ كَلَّا سَوْفَ تَعْلَمُونَ ۝ ثُمَّ كَلَّا سَوْفَ تَعْلَمُونَ ۝ كَلَّا لَوْ تَعْلَمُونَ عِلْمَ الْيَقِينِ ۝ لَتَرَوُنَّ الْجَحِيمَ ۝ ثُمَّ لَتَرَوُنَّهَا عَيْنَ الْيَقِينِ ۝ ثُمَّ لَتُسْأَلُنَّ يَوْمَئِذٍ عَنِ النَّعِيمِ","زیادہ سے زیادہ کی طلب نے تمہیں غافل کر دیا، یہاں تک کہ تم قبروں تک جا پہنچے۔ ہرگز نہیں! عنقریب تم جان لو گے، پھر ہرگز نہیں! عنقریب تم جان لو گے۔ ہرگز نہیں! اگر تم یقینی علم سے جانتے تو ضرور جہنم کو دیکھ لیتے، پھر اسے یقین کی آنکھ سے دیکھو گے، پھر اس دن نعمتوں کے بارے میں ضرور پوچھے جاؤ گے۔","سورۃ التکاثر","Surah At-Takathur","Rivalry in increase distracted you until you visited the graves. No! You will soon know. Again, no! You will soon know. No! If you knew with certainty, you would see the Hellfire, then see it with the eye of certainty, then that Day you will be asked about the blessings.","Surah At-Takathur"),
  _Surah("سورۃ القارعۃ","الْقَارِعَةُ ۝ مَا الْقَارِعَةُ ۝ وَمَا أَدْرَاكَ مَا الْقَارِعَةُ ۝ يَوْمَ يَكُونُ النَّاسُ كَالْفَرَاشِ الْمَبْثُوثِ ۝ وَتَكُونُ الْجِبَالُ كَالْعِهْنِ الْمَنفُوشِ ۝ فَأَمَّا مَن ثَقُلَتْ مَوَازِينُهُ ۝ فَهُوَ فِي عِيشَةٍ رَّاضِيَةٍ ۝ وَأَمَّا مَنْ خَفَّتْ مَوَازِينُهُ ۝ فَأُمُّهُ هَاوِيَةٌ ۝ وَمَا أَدْرَاكَ مَا هِيَهْ ۝ نَارٌ حَامِيَةٌ","کھڑکھڑانے والی! کیا ہے کھڑکھڑانے والی؟ اور آپ کیا جانیں کھڑکھڑانے والی کیا ہے؟ جس دن لوگ بکھرے ہوئے پتنگوں کی طرح ہوں گے اور پہاڑ دھنکی ہوئی اون کی طرح ہوں گے۔ پھر جس کے پلڑے بھاری ہوں گے وہ پسندیدہ زندگی میں ہوگا، اور جس کے پلڑے ہلکے ہوں گے اس کا ٹھکانا ہاویہ ہے۔ اور آپ کیا جانیں وہ کیا ہے؟ دہکتی آگ۔","سورۃ القارعۃ","Surah Al-Qariah","The Striking Hour! What is the Striking Hour? And what will make you know what it is? The Day people will be like scattered moths and mountains like carded wool. Whoever's scales are heavy will be in a pleasing life; whoever's scales are light, his refuge is the Abyss. And what will make you know what it is? A blazing fire.","Surah Al-Qariah"),
  _Surah("سورۃ العادیات","وَالْعَادِيَاتِ ضَبْحًا ۝ فَالْمُورِيَاتِ قَدْحًا ۝ فَالْمُغِيرَاتِ صُبْحًا ۝ فَأَثَرْنَ بِهِ نَقْعًا ۝ فَوَسَطْنَ بِهِ جَمْعًا ۝ إِنَّ الْإِنسَانَ لِرَبِّهِ لَكَنُودٌ ۝ وَإِنَّهُ عَلَىٰ ذَٰلِكَ لَشَهِيدٌ ۝ وَإِنَّهُ لِحُبِّ الْخَيْرِ لَشَدِيدٌ ۝ أَفَلَا يَعْلَمُ إِذَا بُعْثِرَ مَا فِي الْقُبُورِ ۝ وَحُصِّلَ مَا فِي الصُّدُورِ ۝ إِنَّ رَبَّهُم بِهِمْ يَوْمَئِذٍ لَّخَبِيرٌ","قسم ہے دوڑنے والے گھوڑوں کی جو ہانپتے ہیں، پھر ٹاپ مار کر چنگاریاں نکالتے ہیں، پھر صبح کے وقت حملہ کرتے ہیں، پھر اس سے گرد اڑاتے ہیں، پھر اس کے ساتھ جماعت کے بیچ جا گھستے ہیں۔ بے شک انسان اپنے رب کا بڑا ناشکرا ہے، اور وہ اس پر خود گواہ ہے، اور وہ مال کی محبت میں بڑا سخت ہے۔ کیا وہ نہیں جانتا جب قبروں میں جو ہے نکالا جائے گا اور سینوں میں جو ہے ظاہر کیا جائے گا؟ بے شک ان کا رب اس دن ان سے خوب باخبر ہوگا۔","سورۃ العادیات","Surah Al-Adiyat","By the galloping horses panting, striking sparks, raiding at dawn, raising dust and plunging into the midst — indeed man is ungrateful to his Lord, and he himself witnesses it, and he is intense in love of wealth. Does he not know when what is in the graves is overturned and what is in the chests is brought out? That Day their Lord is fully aware of them.","Surah Al-Adiyat"),
  _Surah("سورۃ الزلزال","إِذَا زُلْزِلَتِ الْأَرْضُ زِلْزَالَهَا ۝ وَأَخْرَجَتِ الْأَرْضُ أَثْقَالَهَا ۝ وَقَالَ الْإِنسَانُ مَا لَهَا ۝ يَوْمَئِذٍ تُحَدِّثُ أَخْبَارَهَا ۝ بِأَنَّ رَبَّكَ أَوْحَىٰ لَهَا ۝ يَوْمَئِذٍ يَصْدُرُ النَّاسُ أَشْتَاتًا لِّيُرَوْا أَعْمَالَهُمْ ۝ فَمَن يَعْمَلْ مِثْقَالَ ذَرَّةٍ خَيْرًا يَرَهُ ۝ وَمَن يَعْمَلْ مِثْقَالَ ذَرَّةٍ شَرًّا يَرَهُ","جب زمین اپنی پوری طرح ہلا دی جائے گی اور زمین اپنے بوجھ نکال دے گی اور انسان کہے گا اسے کیا ہوا؟ اس دن وہ اپنی خبریں بیان کرے گی، اس لیے کہ آپ کے رب نے اسے حکم دیا ہوگا۔ اس دن لوگ گروہ گروہ لوٹیں گے تاکہ ان کے اعمال انہیں دکھائے جائیں۔ پھر جس نے ذرہ برابر بھلائی کی وہ اسے دیکھ لے گا، اور جس نے ذرہ برابر برائی کی وہ اسے دیکھ لے گا۔","سورۃ الزلزال","Surah Az-Zalzalah","When the earth is shaken with its quake and brings out its burdens, and man says, what is wrong with it? That Day it will report its news, because your Lord commanded it. That Day people will proceed in groups to be shown their deeds. Whoever does an atom's weight of good will see it, and whoever does an atom's weight of evil will see it.","Surah Az-Zalzalah"),
  _Surah("سورۃ القدر","إِنَّا أَنزَلْنَاهُ فِي لَيْلَةِ الْقَدْرِ ۝ وَمَا أَدْرَاكَ مَا لَيْلَةُ الْقَدْرِ ۝ لَيْلَةُ الْقَدْرِ خَيْرٌ مِّنْ أَلْفِ شَهْرٍ ۝ تَنَزَّلُ الْمَلَائِكَةُ وَالرُّوحُ فِيهَا بِإِذْنِ رَبِّهِم مِّن كُلِّ أَمْرٍ ۝ سَلَامٌ هِيَ حَتَّىٰ مَطْلَعِ الْفَجْرِ","بے شک ہم نے اسے شبِ قدر میں اتارا۔ اور آپ کیا جانیں شبِ قدر کیا ہے؟ شبِ قدر ہزار مہینوں سے بہتر ہے۔ اس میں فرشتے اور روح اپنے رب کے حکم سے ہر کام کے لیے اترتے ہیں۔ وہ فجر کے طلوع تک سلامتی ہے۔","سورۃ القدر","Surah Al-Qadr","Indeed We sent it down on the Night of Decree. And what will make you know what the Night of Decree is? The Night of Decree is better than a thousand months. The angels and the Spirit descend in it by their Lord's permission for every matter. Peace it is until the rising of dawn.","Surah Al-Qadr"),
  _Surah("سورۃ العلق","اقْرَأْ بِاسْمِ رَبِّكَ الَّذِي خَلَقَ ۝ خَلَقَ الْإِنسَانَ مِنْ عَلَقٍ ۝ اقْرَأْ وَرَبُّكَ الْأَكْرَمُ ۝ الَّذِي عَلَّمَ بِالْقَلَمِ ۝ عَلَّمَ الْإِنسَانَ مَا لَمْ يَعْلَمْ","پڑھیے اپنے رب کے نام سے جس نے پیدا کیا، انسان کو جمے ہوئے خون سے پیدا کیا۔ پڑھیے اور آپ کا رب بڑا کریم ہے، جس نے قلم سے سکھایا، انسان کو وہ سکھایا جو وہ نہیں جانتا تھا۔","سورۃ العلق، آیات 1 تا 5","Surah Al-Alaq","Read in the name of your Lord who created, created man from a clot. Read, and your Lord is the Most Generous, who taught by the pen, taught man what he did not know.","Surah Al-Alaq, verses 1-5"),
  _Surah("سورۃ التین","وَالتِّينِ وَالزَّيْتُونِ ۝ وَطُورِ سِينِينَ ۝ وَهَٰذَا الْبَلَدِ الْأَمِينِ ۝ لَقَدْ خَلَقْنَا الْإِنسَانَ فِي أَحْسَنِ تَقْوِيمٍ ۝ ثُمَّ رَدَدْنَاهُ أَسْفَلَ سَافِلِينَ ۝ إِلَّا الَّذِينَ آمَنُوا وَعَمِلُوا الصَّالِحَاتِ فَلَهُمْ أَجْرٌ غَيْرُ مَمْنُونٍ ۝ فَمَا يُكَذِّبُكَ بَعْدُ بِالدِّينِ ۝ أَلَيْسَ اللَّهُ بِأَحْكَمِ الْحَاكِمِينَ","قسم ہے انجیر اور زیتون کی، اور طورِ سینین کی، اور اس امن والے شہر کی، بے شک ہم نے انسان کو بہترین ساخت میں پیدا کیا، پھر اسے سب سے نچلے درجے کی طرف لوٹا دیا، سوائے ان لوگوں کے جو ایمان لائے اور نیک عمل کیے، ان کے لیے نہ ختم ہونے والا اجر ہے۔ پھر اس کے بعد آپ کو جزا کے جھٹلانے پر کیا چیز آمادہ کرتی ہے؟ کیا اللہ سب حاکموں سے بڑا حاکم نہیں؟","سورۃ التین","Surah At-Tin","By the fig and the olive, by Mount Sinai, and by this secure city — We created man in the best form, then returned him to the lowest of the low, except those who believe and do righteous deeds; theirs is an unending reward. What then makes you deny the Judgement? Is Allah not the most just of judges?","Surah At-Tin"),
  _Surah("سورۃ الشرح","أَلَمْ نَشْرَحْ لَكَ صَدْرَكَ ۝ وَوَضَعْنَا عَنكَ وِزْرَكَ ۝ الَّذِي أَنقَضَ ظَهْرَكَ ۝ وَرَفَعْنَا لَكَ ذِكْرَكَ ۝ فَإِنَّ مَعَ الْعُسْرِ يُسْرًا ۝ إِنَّ مَعَ الْعُسْرِ يُسْرًا ۝ فَإِذَا فَرَغْتَ فَانصَبْ ۝ وَإِلَىٰ رَبِّكَ فَارْغَب","کیا ہم نے آپ کے لیے آپ کا سینہ نہیں کھول دیا؟ اور آپ سے آپ کا بوجھ اتار دیا جس نے آپ کی کمر توڑ رکھی تھی؟ اور آپ کے لیے آپ کا ذکر بلند کر دیا۔ پس بے شک تنگی کے ساتھ آسانی ہے، بے شک تنگی کے ساتھ آسانی ہے۔ پھر جب فارغ ہوں تو محنت کریں، اور اپنے رب کی طرف رغبت کریں۔","سورۃ الشرح","Surah Ash-Sharh","Did We not expand your chest for you, remove your burden that weighed down your back, and raise your renown? Indeed, with hardship comes ease; indeed, with hardship comes ease. So when you are free, strive, and turn to your Lord.","Surah Ash-Sharh"),
  _Surah("سورۃ الضحىٰ","وَالضُّحَىٰ ۝ وَاللَّيْلِ إِذَا سَجَىٰ ۝ مَا وَدَّعَكَ رَبُّكَ وَمَا قَلَىٰ ۝ وَلَلْآخِرَةُ خَيْرٌ لَّكَ مِنَ الْأُولَىٰ ۝ وَلَسَوْفَ يُعْطِيكَ رَبُّكَ فَتَرْضَىٰ ۝ أَلَمْ يَجِدْكَ يَتِيمًا فَآوَىٰ ۝ وَوَجَدَكَ ضَالًّا فَهَدَىٰ ۝ وَوَجَدَكَ عَائِلًا فَأَغْنَىٰ ۝ فَأَمَّا الْيَتِيمَ فَلَا تَقْهَرْ ۝ وَأَمَّا السَّائِلَ فَلَا تَنْهَرْ ۝ وَأَمَّا بِنِعْمَةِ رَبِّكَ فَحَدِّثْ","قسم ہے چڑھتے دن کی، اور رات کی جب وہ چھا جائے، آپ کے رب نے نہ آپ کو چھوڑا اور نہ ناراض ہوا۔ اور آخرت آپ کے لیے دنیا سے بہتر ہے۔ اور عنقریب آپ کا رب آپ کو اتنا دے گا کہ آپ راضی ہو جائیں گے۔ کیا اس نے آپ کو یتیم پا کر ٹھکانا نہیں دیا؟ اور آپ کو راہ سے ناواقف پا کر ہدایت دی، اور آپ کو محتاج پا کر غنی کر دیا۔ پس یتیم پر سختی نہ کریں، اور مانگنے والے کو نہ جھڑکیں، اور اپنے رب کی نعمت کا ذکر کریں۔","سورۃ الضحىٰ","Surah Ad-Duha","By the morning brightness and the night when it covers — your Lord has not forsaken you nor is He displeased. The Hereafter is better for you than this world, and your Lord will give you until you are satisfied. Did He not find you an orphan and shelter you, find you lost and guide you, find you poor and enrich you? So do not oppress the orphan, do not repel the beggar, and proclaim your Lord's favour.","Surah Ad-Duha"),
  _Surah("سورۃ الأعلىٰ","سَبِّحِ اسْمَ رَبِّكَ الْأَعْلَى ۝ الَّذِي خَلَقَ فَسَوَّىٰ ۝ وَالَّذِي قَدَّرَ فَهَدَىٰ ۝ وَالَّذِي أَخْرَجَ الْمَرْعَىٰ ۝ فَجَعَلَهُ غُثَاءً أَحْوَىٰ","اپنے سب سے بلند رب کے نام کی تسبیح کریں، جس نے پیدا کیا پھر درست کیا، اور جس نے اندازہ مقرر کیا پھر ہدایت دی، اور جس نے چارہ نکالا پھر اسے سیاہ کوڑا کر دیا۔","سورۃ الأعلىٰ، آیات 1 تا 5","Surah Al-Ala","Glorify the name of your Lord, the Most High, who created and proportioned, who decreed and guided, who brought out the pasture and made it dark stubble.","Surah Al-Ala, verses 1-5"),
  _Surah("سورۃ الطارق","وَالسَّمَاءِ وَالطَّارِقِ ۝ وَمَا أَدْرَاكَ مَا الطَّارِقُ ۝ النَّجْمُ الثَّاقِبُ ۝ إِن كُلُّ نَفْسٍ لَّمَّا عَلَيْهَا حَافِظٌ","قسم ہے آسمان کی اور رات کو آنے والے کی، اور آپ کیا جانیں رات کو آنے والا کیا ہے؟ چمکتا ہوا ستارہ۔ کوئی جان نہیں مگر اس پر ایک نگہبان ہے۔","سورۃ الطارق، آیات 1 تا 4","Surah At-Tariq","By the sky and the night visitor — and what will make you know what the night visitor is? The piercing star. There is no soul but it has a guardian over it.","Surah At-Tariq, verses 1-4"),
  _Surah("سورۃ البینۃ","لَمْ يَكُنِ الَّذِينَ كَفَرُوا مِنْ أَهْلِ الْكِتَابِ وَالْمُشْرِكِينَ مُنفَكِّينَ حَتَّىٰ تَأْتِيَهُمُ الْبَيِّنَةُ ۝ رَسُولٌ مِّنَ اللَّهِ يَتْلُو صُحُفًا مُّطَهَّرَةً ۝ فِيهَا كُتُبٌ قَيِّمَةٌ","اہلِ کتاب اور مشرکین میں سے کفر کرنے والے باز آنے والے نہ تھے یہاں تک کہ ان کے پاس واضح دلیل آ جائے: اللہ کی طرف سے رسول جو پاک صحیفے پڑھتا ہے، جن میں درست احکام ہیں۔","سورۃ البینۃ، آیات 1 تا 3","Surah Al-Bayyinah","Those who disbelieved among the People of the Book and the polytheists would not desist until clear evidence came to them: a Messenger from Allah reciting purified pages containing upright decrees.","Surah Al-Bayyinah, verses 1-3"),
];

const _surahs = <_Surah>[..._themedVerses, ..._shortSurahs];

/// Rotating surah splash. Tap anywhere or horizontal swipe dismisses it.
/// No button, no hint text. Each opening shows a new entry from a
/// per-device shuffled cycle (themed verses first, then short surahs);
/// nothing repeats until the whole cycle has shown once.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  double _dragX = 0;
  bool _leaving = false;
  late final AnimationController _shine;
  late final Animation<double> _sweep;
  late final Animation<double> _glow;

  @override
  void initState() {
    super.initState();
    _loadIndex();
    // Golden light sweep across the screen, repeating gently.
    _shine = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 3400));
    _sweep = CurvedAnimation(parent: _shine, curve: Curves.easeInOut);
    _glow = TweenSequence<double>([
      TweenSequenceItem(
          tween: Tween(begin: 0.0, end: 1.0)
              .chain(CurveTween(curve: Curves.easeOut)),
          weight: 45),
      TweenSequenceItem(
          tween: Tween(begin: 1.0, end: 0.35)
              .chain(CurveTween(curve: Curves.easeInOut)),
          weight: 55),
    ]).animate(_shine);
    _shine.repeat();
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  /// Per-device shuffled cycle: themed verses first (shuffled), then
  /// short surahs (shuffled). Every opening takes the next entry, so no
  /// surah/verse repeats until the whole cycle has shown once; then a
  /// fresh shuffle starts, avoiding the last-shown entry first.
  /// First ever opening shows Ar-Rahman 55:13.
  Future<void> _loadIndex() async {
    final p = await SharedPreferences.getInstance();
    final n = _surahs.length;
    var order = (p.getStringList("surah_order") ?? [])
        .map(int.tryParse)
        .whereType<int>()
        .toList();
    var pos = p.getInt("surah_pos") ?? 0;
    final last = p.getInt("surah_last");
    final valid = order.length == n &&
        order.toSet().length == n &&
        order.every((i) => i >= 0 && i < n);
    if (!valid || pos >= n) {
      final rnd = Random();
      final themed = List.generate(_themedVerses.length, (i) => i)
        ..shuffle(rnd);
      final shorts = List.generate(
          _shortSurahs.length, (i) => _themedVerses.length + i)
        ..shuffle(rnd);
      order = [...themed, ...shorts];
      if (last == null) {
        // Very first opening: Ar-Rahman 55:13 (index 0) first.
        order.remove(0);
        order.insert(0, 0);
      } else if (order.first == last && order.length > 1) {
        final t = order[0];
        order[0] = order[1];
        order[1] = t;
      }
      pos = 0;
    }
    final next = order[pos];
    await p.setStringList(
        "surah_order", order.map((i) => i.toString()).toList());
    await p.setInt("surah_pos", pos + 1);
    await p.setInt("surah_last", next);
    if (mounted) setState(() => _index = next);
  }

  void _dismiss() {
    if (_leaving) return;
    setState(() => _leaving = true);
    Future.delayed(const Duration(milliseconds: 350), widget.onDone);
  }

  @override
  Widget build(BuildContext context) {
    final isUrdu = AppScope.of(context).isUrdu;
    final surah = _surahs[_index];
    return Material(
      color: Colors.transparent,
      child: DefaultTextStyle(
        style: const TextStyle(decoration: TextDecoration.none, color: Colors.white),
        child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _dismiss,
      onHorizontalDragUpdate: (d) => setState(() => _dragX += d.delta.dx),
      onHorizontalDragEnd: (d) {
        if (_dragX.abs() > 60 || (d.primaryVelocity ?? 0).abs() > 250) {
          _dismiss();
        } else {
          setState(() => _dragX = 0);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(
            _leaving ? -MediaQuery.of(context).size.width : _dragX, 0, 0),
        decoration: const BoxDecoration(gradient: headerGradient),
        child: SafeArea(
          child: Stack(children: [
            // Option 3 (Shan's choice): light simple premium — thin double
            // golden frame, 8-point stars in corners, subtle falling petals.
            const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _PremiumPetalsPainter()))),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 52),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Center(
                  child: Container(
                  width: (MediaQuery.of(context).size.width - 28)
                      .clamp(280.0, 560.0),
                  constraints: const BoxConstraints(maxWidth: 560),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    border: Border.all(
                        color: AppColors.gold.withValues(alpha: 0.45),
                        width: 1.4),
                    // Mihrab arch frame: tall rounded top, calm corners.
                    borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(180),
                        bottom: Radius.circular(32)),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black38,
                          blurRadius: 60,
                          offset: Offset(0, 24)),
                    ],
                  ),
                  child: AnimatedBuilder(
                    animation: _shine,
                    builder: (context, child) => Opacity(
                      opacity: (0.25 + 0.75 * _sweep.value).clamp(0.0, 1.0),
                      child: child,
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
                    // fix68: Logo F centred at the top side, gold ring.
                    Container(
                      width: 68, height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.9), width: 2),
                        boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.45), blurRadius: 26, spreadRadius: 2)],
                      ),
                      child: ClipOval(child: Image.asset("assets/icon.png", fit: BoxFit.cover)),
                    ),
                    const SizedBox(height: 12),
                    // fix68: mill title moved up, under the logo.
                    const SizedBox(
                      width: double.infinity,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text("Al Ittefaq Rice Mill",
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, decoration: TextDecoration.none)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    AnimatedBuilder(
                      animation: _glow,
                      builder: (context, child) => Container(
                        width: 420,
                        constraints: const BoxConstraints(maxWidth: 420),
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(color: AppColors.gold.withValues(alpha: 0.85), width: 1.6),
                          gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0.03)]),
                          boxShadow: [
                            BoxShadow(color: AppColors.gold.withValues(alpha: 0.55 * _glow.value), blurRadius: 42 * _glow.value, spreadRadius: 6 * _glow.value),
                            const BoxShadow(color: Colors.black45, blurRadius: 24, offset: Offset(0, 10)),
                          ],
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(21),
                            border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
                            color: const Color(0xFF062B1D).withValues(alpha: 0.55),
                          ),
                          child: child,
                        ),
                      ),
                      child: const SizedBox(
                        width: double.infinity,
                        child: Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text(
                            "بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFFF3D98B),
                                fontSize: 30,
                                height: 1.6,
                                fontWeight: FontWeight.w900,
                                fontFamilyFallback: ["Amiri", "Scheherazade New", "NotoNaskhArabic", "NotoNastaliqUrdu"],
                                decoration: TextDecoration.none,),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const SizedBox(width: 170, height: 44, child: CustomPaint(painter: _RoseSprigPainter())),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        surah.arabic,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 25,
                          height: 1.95,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF0D79A),
                          fontFamilyFallback: [
                            "Amiri",
                            "Scheherazade New",
                            "NotoNaskhArabic",
                            "NotoNastaliqUrdu"
                          ],
                          decoration: TextDecoration.none,
                        ),
                      ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          surah.urdu,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFF4F8F5),
                            fontSize: 15,
                            height: 1.9,
                            decoration: TextDecoration.none,
                            fontFamilyFallback: [
                              "NotoNastaliqUrdu",
                              "NotoNaskhArabic"
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          surah.english,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 12.5,
                              height: 1.55,
                              decoration: TextDecoration.none),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: AppColors.gold.withValues(alpha: 0.65)),
                      ),
                      child: Text(
                        isUrdu ? surah.citeUr : surah.citeEn,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Color(0xFFF3D98B),
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            decoration: TextDecoration.none),
                      ),
                    ),
                  ]),
                    ),
                  ),
                  ),
                ),
              ),
            ),
            // fix68: 'Powered by Shan' — small golden text with the
            // signature-style Shan mark gently blinking at the bottom.
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(
                child: AnimatedBuilder(
                  animation: _glow,
                  builder: (context, child) => Opacity(
                    opacity: 0.55 + 0.45 * _glow.value,
                    child: child,
                  ),
                  child: const Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        'Powered by ',
                        style: TextStyle(
                          color: Color(0xFFF3D98B),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      ShanGoldenMark(),
                    ]),
                  ),
                ),
              ),
            ),
            // fix68: soft dim golden light over the full screen.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 1.1,
                      colors: [
                        AppColors.gold.withValues(alpha: 0.10),
                        AppColors.gold.withValues(alpha: 0.04),
                        Colors.transparent,
                      ],
                      stops: const [0, 0.55, 1],
                    ),
                  ),
                ),
              ),
            ),
            // Golden light sweep: a soft diagonal shine band passes once
            // across the whole screen; text stays readable underneath.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _sweep,
                  builder: (context, _) {
                    final size = MediaQuery.of(context).size;
                    final bandWidth = size.width * 0.55;
                    final x = -bandWidth +
                        (size.width + bandWidth * 2) * _sweep.value;
                    return Stack(children: [
                      Positioned(
                        left: x,
                        top: -size.height * 0.25,
                        width: bandWidth,
                        height: size.height * 1.5,
                        child: Transform.rotate(
                          angle: 0.42,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  Colors.transparent,
                                  AppColors.gold.withValues(alpha: 0.10),
                                  Colors.white.withValues(alpha: 0.22),
                                  AppColors.gold.withValues(alpha: 0.14),
                                  Colors.transparent,
                                ],
                                stops: const [0, 0.35, 0.5, 0.65, 1],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ]);
                  },
                ),
              ),
            ),
          ]),
        ),
      ),
      ),
      ),
    );
  }
}

/// Option 3 premium frame: thin double golden border, 8-point stars in
/// the four corners and six subtle rose petals (positions/rotations from
/// Shan's chosen demo). No lines over the Arabic text.
class _PremiumPetalsPainter extends CustomPainter {
  const _PremiumPetalsPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final gold = Paint()..style = PaintingStyle.stroke..strokeWidth = 1
      ..color = AppColors.gold.withValues(alpha: 0.5);
    canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(18, 18, size.width - 36, size.height - 36),
        const Radius.circular(6)), gold);
    gold.color = AppColors.gold.withValues(alpha: 0.2);
    canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(24, 24, size.width - 48, size.height - 48),
        const Radius.circular(4)), gold);
    for (final c in [const Offset(21, 21), Offset(size.width - 21, 21),
        Offset(21, size.height - 21), Offset(size.width - 21, size.height - 21)]) {
      _star8(canvas, c, 13);
    }
    // (x fraction, y fraction, width, rotation degrees) — demo variant 3.
    const petals = [
      (0.91, 0.16, 26.0, 28.0), (0.08, 0.23, 19.0, -36.0),
      (0.94, 0.52, 22.0, 64.0), (0.07, 0.60, 17.0, -58.0),
      (0.11, 0.83, 24.0, 18.0), (0.90, 0.76, 18.0, -22.0),
    ];
    for (final (fx, fy, w, deg) in petals) {
      _petal(canvas, Offset(size.width * fx, size.height * fy), w, deg);
    }
  }
  void _star8(Canvas canvas, Offset c, double r) {
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2
      ..color = AppColors.gold.withValues(alpha: 0.85);
    for (final a in [0.0, pi / 4]) {
      final path = Path();
      for (var i = 0; i < 4; i++) {
        final ang = a + i * pi / 2;
        final pt = c + Offset(cos(ang) * r, sin(ang) * r);
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      path.close(); canvas.drawPath(path, paint);
    }
    canvas.drawCircle(c, 2.4, Paint()..color = AppColors.gold);
  }
  void _petal(Canvas canvas, Offset c, double w, double deg) {
    canvas.save(); canvas.translate(c.dx, c.dy); canvas.rotate(deg * pi / 180);
    final h = w * 1.4;
    final path = Path()
      ..moveTo(0, -h / 2)
      ..cubicTo(w * 0.8, -h * 0.2, w * 0.9, h * 0.25, 0, h / 2)
      ..cubicTo(-w * 0.9, h * 0.25, -w * 0.8, -h * 0.2, 0, -h / 2);
    canvas.drawPath(path, Paint()
      ..shader = LinearGradient(colors: [
        const Color(0xFFE8A0B4).withValues(alpha: 0.55),
        const Color(0xFFC25E7A).withValues(alpha: 0.45),
      ]).createShader(Rect.fromCenter(center: Offset.zero, width: w, height: h)));
    canvas.drawLine(Offset(0, -h * 0.35), Offset(0, h * 0.4),
        Paint()..color = const Color(0xFF8C3549).withValues(alpha: 0.35)..strokeWidth = 1);
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Small rose sprig divider under the Bismillah (demo variant 3).
class _RoseSprigPainter extends CustomPainter {
  const _RoseSprigPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2, cy = size.height / 2;
    final stem = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6
      ..color = AppColors.gold.withValues(alpha: 0.8);
    canvas.drawLine(Offset(6, cy), Offset(cx - 26, cy), stem);
    canvas.drawLine(Offset(cx + 26, cy), Offset(size.width - 6, cy), stem);
    // leaves
    for (final dir in [-1.0, 1.0]) {
      for (var i = 0; i < 3; i++) {
        final x = cx + dir * (34 + i * 18);
        final leaf = Path()
          ..moveTo(x, cy)
          ..quadraticBezierTo(x + dir * 8, cy - 12, x + dir * 18, cy - 10)
          ..quadraticBezierTo(x + dir * 8, cy - 2, x, cy);
        canvas.drawPath(leaf, Paint()..color = const Color(0xFF7FB069).withValues(alpha: 0.65));
      }
    }
    // rose: layered petals
    for (final (r, col) in [(15.0, 0xFFC25E7A), (11.0, 0xFFD97B96), (7.0, 0xFFE8A0B4)]) {
      for (var i = 0; i < 6; i++) {
        final a = i * pi / 3;
        canvas.drawCircle(Offset(cx + cos(a) * r * 0.55, cy + sin(a) * r * 0.55),
            r * 0.62, Paint()..color = Color(col).withValues(alpha: 0.9));
      }
    }
    canvas.drawCircle(Offset(cx, cy), 4.5,
        Paint()..color = AppColors.gold.withValues(alpha: 0.95));
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
