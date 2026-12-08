"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.CANONICAL_ARTISTS = void 0;
exports.getCanonicalArtist = getCanonicalArtist;
exports.splitArtistString = splitArtistString;
exports.normalizeArtistName = normalizeArtistName;
exports.isFakeOrNumericArtistName = isFakeOrNumericArtistName;
exports.cleanArtistNames = cleanArtistNames;
const indic_transliterator_js_1 = require("./indic-transliterator.js");
exports.CANONICAL_ARTISTS = {
    "a. r. rahman": {
        name: "A. R. Rahman",
        bio: "Allah Rakha Rahman is an Indian musical composer, record producer, singer and songwriter who works predominantly in Indian cinema. Globally acclaimed as 'The Mozart of Madras', he has won two Academy Awards, two Grammy Awards, a BAFTA Award, and a Golden Globe. Top tracks: Jai Ho, Kun Faya Kun, Dil Se Re, Maahi Ve.",
        birthDate: "1967-01-06",
        imageUrl: "https://c.saavncdn.com/artists/AR_Rahman_002_20210120084455_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/AR_Rahman_002_20210120084455_500x500.jpg"
    },
    "anirudh ravichander": {
        name: "Anirudh Ravichander",
        bio: "Anirudh Ravichander is an Indian music composer and singer who works predominantly in Tamil films. Known for his high-energy scores and viral hits since his debut with 'Why This Kolaveri Di'. Top tracks: Vaathi Coming, Arabic Kuthu, Hukum, Naa Ready.",
        birthDate: "1990-10-16",
        imageUrl: "https://c.saavncdn.com/artists/Anirudh_Ravichander_003_20260121134149_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Anirudh_Ravichander_003_20260121134149_500x500.jpg"
    },
    "harris jayaraj": {
        name: "Harris Jayaraj",
        bio: "Harris Jayaraj is a celebrated Indian film composer known for his melodic sensibilities and unique soundscapes in Tamil and Telugu cinema. He has won multiple Filmfare Awards. Top tracks: Vaseegara, Ennamo Yeadho, Mundhinam Paarthene, Anjalay.",
        birthDate: "1975-01-08",
        imageUrl: "https://c.saavncdn.com/artists/Harris_Jayaraj_002_20230718071330_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Harris_Jayaraj_002_20230718071330_500x500.jpg"
    },
    "yuvan shankar raja": {
        name: "Yuvan Shankar Raja",
        bio: "Yuvan Shankar Raja as effectively defined the sound of contemporary Tamil cinema. The son of legendary Ilaiyaraaja, he is known as the 'BGM King'. Top tracks: Loosu Penne, Oru Naalil, Pogathey, High On Love.",
        birthDate: "1979-08-31",
        imageUrl: "https://cdn-images.dzcdn.net/images/artist/1dbf7d81a2e964d9c707e53478407974/1000x1000-000000-80-0-0.jpg",
        coverUrl: "https://cdn-images.dzcdn.net/images/artist/1dbf7d81a2e964d9c707e53478407974/1000x1000-000000-80-0-0.jpg"
    },
    "sid sriram": {
        name: "Sid Sriram",
        bio: "Sid Sriram is an Indian-American Carnatic musician, music producer, and playback singer known for his soulful, expressive voice across Tamil, Telugu, and indie music. Top tracks: Srivalli, Kannaana Kanney, Adiye, Ennodu Nee Irundhaal.",
        birthDate: "1990-03-17",
        imageUrl: "https://cdn-images.dzcdn.net/images/artist/fbe3e1d17fc6958e047f011f74233f82/1000x1000-000000-80-0-0.jpg",
        coverUrl: "https://cdn-images.dzcdn.net/images/artist/fbe3e1d17fc6958e047f011f74233f82/1000x1000-000000-80-0-0.jpg"
    },
    "justin bieber": {
        name: "Justin Bieber",
        bio: "Justin Drew Bieber is a Canadian singer recognized for his musical versatility and genre-spanning work.",
        birthDate: "1994-03-01",
        imageUrl: "https://c.saavncdn.com/artists/Justin_Bieber_005_20201127112218_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Justin_Bieber_005_20201127112218_500x500.jpg"
    },
    "the kid laroi": {
        name: "The Kid LAROI",
        bio: "Charlton Kenneth Jeffrey Howard, known professionally as The Kid LAROI, is an Australian rapper and singer.",
        birthDate: "2003-08-17",
        imageUrl: "https://cdn-images.dzcdn.net/images/artist/ced3d1693e8b8add20a9e40bd01eeb2e/1000x1000-000000-80-0-0.jpg",
        coverUrl: "https://cdn-images.dzcdn.net/images/artist/ced3d1693e8b8add20a9e40bd01eeb2e/1000x1000-000000-80-0-0.jpg"
    },
    "taylor swift": {
        name: "Taylor Swift",
        bio: "Taylor Alison Swift is an American singer-songwriter.",
        birthDate: "1989-12-13",
        imageUrl: "https://cdn-images.dzcdn.net/images/artist/cc2495870fe1a792ad0cdb05501ad5ec/1000x1000-000000-80-0-0.jpg",
        coverUrl: "https://cdn-images.dzcdn.net/images/artist/cc2495870fe1a792ad0cdb05501ad5ec/1000x1000-000000-80-0-0.jpg"
    },
    "billie eilish": {
        name: "Billie Eilish",
        bio: "Billie Eilish Pirate Baird O'Connell is an American singer-songwriter.",
        birthDate: "2001-12-18",
        imageUrl: "https://cdn-images.dzcdn.net/images/artist/8eab1a9a644889aabaca1e193e05f984/1000x1000-000000-80-0-0.jpg",
        coverUrl: "https://cdn-images.dzcdn.net/images/artist/8eab1a9a644889aabaca1e193e05f984/1000x1000-000000-80-0-0.jpg"
    },
    "ariana grande": {
        name: "Ariana Grande",
        bio: "Ariana Grande-Butera is an American singer, songwriter, and actress.",
        birthDate: "1993-06-26",
        imageUrl: "https://cdn-images.dzcdn.net/images/artist/721d8fab84b315502de422b8d0901509/1000x1000-000000-80-0-0.jpg",
        coverUrl: "https://cdn-images.dzcdn.net/images/artist/721d8fab84b315502de422b8d0901509/1000x1000-000000-80-0-0.jpg"
    },
    "g. v. prakash kumar": {
        name: "G. V. Prakash Kumar",
        bio: "G. V. Prakash Kumar is an Indian actor, music composer, and singer who has worked predominantly in Tamil cinema. He is a National Film Award winner. Top tracks: Pookkal Pookkum, Pirai Thedum, Veyilodu Vilayadu, Celebration of Life.",
        birthDate: "1987-06-13",
        imageUrl: "https://c.saavncdn.com/artists/G_V__Prakash_Kumar_003_20251113063655_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/G_V__Prakash_Kumar_003_20251113063655_500x500.jpg"
    },
    "d. imman": {
        name: "D. Imman",
        bio: "D. Imman is an Indian film composer and singer known for his soulful melodies and rural-themed scores in Tamil cinema. Winner of National Film Award for Viswasam. Top tracks: Kannaana Kanney, Onnavitta Yaarumillai, Gaandakannazhagi, Adchithooku.",
        birthDate: "1983-01-24",
        imageUrl: "https://is1-ssl.mzstatic.com/image/thumb/Music123/v4/31/09/b2/3109b228-528d-c03c-e305-7987f515d667/886443574151.jpg/600x600bb.jpg",
        coverUrl: "https://is1-ssl.mzstatic.com/image/thumb/Music123/v4/31/09/b2/3109b228-528d-c03c-e305-7987f515d667/886443574151.jpg/600x600bb.jpg"
    },
    "santhosh narayanan": {
        name: "Santhosh Narayanan",
        bio: "Santhosh Narayanan is an Indian film composer and musician known for his experimental and grounded music in the Tamil film industry. Top tracks: Enjoy Enjaami, Rakita Rakita, Nerippu Da, Sirikkadhey.",
        birthDate: "1983-05-15",
        imageUrl: "https://c.saavncdn.com/artists/Santhosh_Narayanan_002_20250527101718_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Santhosh_Narayanan_002_20250527101718_500x500.jpg"
    },
    "sam c. s.": {
        name: "Sam C. S.",
        bio: "Sam C. S. is a prolific music composer and producer known for his intense background scores in Tamil, Telugu, and Malayalam films. Top tracks: Vikram Vedha Theme, Kaithi Theme, Kannu Thangom, Karuppu Vellai.",
        birthDate: "1986-07-30",
        imageUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features124/v4/51/3b/b8/513bb8d5-f934-0da8-9650-be89a3a3c37f/mza_3068448473619100532.png/600x600bb.jpg",
        coverUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features124/v4/51/3b/b8/513bb8d5-f934-0da8-9650-be89a3a3c37f/mza_3068448473619100532.png/600x600bb.jpg"
    },
    "hip hop tamizha": {
        name: "Hiphop Tamizha",
        bio: "Hip Hop Tamizha (Adhi) is a pioneering Indian musical duo/artist credited with introducing Hip Hop to Tamil cinema and independent music. Top tracks: Club le Mabbu le, Vaadi Pulla Vaadi, Takkaru Takkaru, Paisa Note.",
        birthDate: "1990-02-20",
        imageUrl: "https://c.saavncdn.com/artists/Hiphop_Tamizha_002_20230315131424_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Hiphop_Tamizha_002_20230315131424_500x500.jpg"
    },
    "thaman s": {
        name: "Thaman S",
        bio: "Thaman S is a highly successful Indian film composer who predominantly works in Telugu and Tamil cinema, known for his upbeat commercial hits. Top tracks: Butta Bomma, Ramuloo Ramulaa, Kalavathi, Ranjithame.",
        birthDate: "1983-11-16",
        imageUrl: "https://c.saavncdn.com/artists/Thaman_S__007_20231106094011_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Thaman_S__007_20231106094011_500x500.jpg"
    },
    "ilaiyaraaja": {
        name: "Ilaiyaraaja",
        bio: "Ilaiyaraaja is a legendary Indian film composer, songwriter, and singer with over 7,000 songs and 1,000 film scores to his credit. He is a multi-time National Award winner. Top tracks: Thendral Vanthu, En Kanmani, Raja Raja Chozhan, Sundari Kannal.",
        birthDate: "1943-06-03",
        imageUrl: "https://c.saavncdn.com/artists/Ilaiyaraaja_001_20251020081419_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Ilaiyaraaja_001_20251020081419_500x500.jpg"
    },
    "sean roldan": {
        name: "Sean Roldan",
        bio: "Sean Roldan is an Indian composer and singer known for his fusion of folk, blues, and classical music in Tamil cinema. Top tracks: Mayakkuraane, Puli Manga Pulip, Kannama, Vaa Rayil Vidalaam.",
        birthDate: "1988-12-27",
        imageUrl: "https://c.saavncdn.com/artists/Sean_Roldan_000_20220601072935_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Sean_Roldan_000_20220601072935_500x500.jpg"
    },
    "ghibran": {
        name: "Ghibran",
        bio: "Ghibran is an Indian music composer known for his sophisticated arrangements and work in critically acclaimed Tamil and Telugu films. Top tracks: Sara Sara Saara Kaathu, Enadhuyire, Thalaivan Theme, Neeyum Naanum.",
        birthDate: "1980-08-12",
        imageUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/80/3a/b8/803ab878-4d72-5183-fa15-e0b1ad2c4288/pr_source.png/600x600bb.jpg",
        coverUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/80/3a/b8/803ab878-4d72-5183-fa15-e0b1ad2c4288/pr_source.png/600x600bb.jpg"
    },
    "sai abhyankkar": {
        name: "Sai Abhyankkar",
        bio: "Sai Abhyankkar is a rising star in Indian independent music, known for his global viral hit 'Katchi Sera' which blended contemporary pop with traditional roots. Top tracks: Katchi Sera, Aasa Kooda, Modern Love Theme.",
        birthDate: "2004-02-23",
        imageUrl: "https://c.saavncdn.com/artists/Sai_Abhyankkar_003_20250707122433_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Sai_Abhyankkar_003_20250707122433_500x500.jpg"
    },
    "deva": {
        name: "Deva",
        bio: "Deva is a veteran Indian film composer and singer who has worked on over 400 films. Known as 'Thenisai Thendral', he is famous for his high-energy 'Gaana' songs and melodic background scores. Top tracks: Thillana Thillana, Nilavai Konduva, Karupputhan Enakku Pudichu, Kotapatti Rottuayile.",
        birthDate: "1950-11-20",
        imageUrl: "https://is1-ssl.mzstatic.com/image/thumb/Music128/v4/71/61/2d/71612d86-487b-2f1f-8414-b8a3ed8b53eb/191773236113.jpg/600x600bb.jpg",
        coverUrl: "https://is1-ssl.mzstatic.com/image/thumb/Music128/v4/71/61/2d/71612d86-487b-2f1f-8414-b8a3ed8b53eb/191773236113.jpg/600x600bb.jpg"
    },
    "devi sri prasad": {
        name: "Devi Sri Prasad",
        bio: "Devi Sri Prasad (DSP) is a dominant Indian film composer and singer known for his energetic scores and chart-busting dance numbers in Telugu and Tamil cinema. Top tracks: Oo Antava, Pushpa Pushpa, Srivalli, Seeti Maar.",
        birthDate: "1979-08-02",
        imageUrl: "https://c.saavncdn.com/artists/Devi_Sri_Prasad_008_20250619062824_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Devi_Sri_Prasad_008_20250619062824_500x500.jpg"
    },
    "sushin shyam": {
        name: "Sushin Shyam",
        bio: "Sushin Shyam is an acclaimed Indian music composer, producer, and singer who predominantly works in Malayalam cinema. Winner of the Kerala State Film Award for Best Music Director (Kumbalangi Nights, Romancham, Aavesham, Manjummel Boys). Top tracks: Jaada, Illuminati, Mathaapithakkale, Cherathukal.",
        birthDate: "1992-02-13",
        imageUrl: "https://c.saavncdn.com/artists/Sushin_Shyam_002_20250707125538_500x500.jpg",
        coverUrl: "https://c.saavncdn.com/artists/Sushin_Shyam_002_20250707125538_500x500.jpg"
    }
};
// Common aliases and misspellings mapping to canonical names
const ALIASES = {
    "sushin": "sushin shyam",
    "sushin shyam": "sushin shyam",
    "ar rahman": "a. r. rahman",
    "a r rahman": "a. r. rahman",
    "a.r.rahman": "a. r. rahman",
    "sai abhyankkar": "sai abhyankkar",
    "hip hop tamizha (aadhi)": "hip hop tamizha",
    "hiphop tamizha (aadhi)": "hip hop tamizha",
    "hiphop tamizha": "hip hop tamizha",
    "hip hop tamizha": "hip hop tamizha",
    "aadhi": "hip hop tamizha",
    "sam cs": "sam c. s.",
    "sam c s": "sam c. s.",
    "ghantasaala sai srinivas": "thaman s",
    "thaman": "thaman s",
    "thaman s": "thaman s",
    "s. thaman": "thaman s",
    "s thaman": "thaman s",
    "gv prakash": "g. v. prakash kumar",
    "g v prakash": "g. v. prakash kumar",
    "gv prakash kumar": "g. v. prakash kumar",
    "g.v. prakash kumar": "g. v. prakash kumar",
    "g.v.prakash kumar": "g. v. prakash kumar",
    "harris jeyaraj": "harris jayaraj",
    "harris jayraj": "harris jayaraj",
    "ilayaraja": "ilaiyaraaja",
    "yuvan": "yuvan shankar raja",
    "u1": "yuvan shankar raja",
    "sean roldan": "sean roldan",
    "dsp": "devi sri prasad",
    "devi sri prasad": "devi sri prasad",
    "deva": "deva",
};
/**
 * Robust canonical artist lookup: handles spaces, dots, aliases, and punctuation
 */
function getCanonicalArtist(input) {
    if (!input || typeof input !== 'string')
        return null;
    const clean = input
        .toLowerCase()
        .replace(/^(?:artist|itunes-artist|itunes|yt-artist|sp-artist|canonical)-/, '')
        .trim();
    const norm = clean.replace(/[^a-z0-9]/g, '');
    if (!norm)
        return null;
    if (exports.CANONICAL_ARTISTS[clean])
        return exports.CANONICAL_ARTISTS[clean];
    if (ALIASES[clean] && exports.CANONICAL_ARTISTS[ALIASES[clean]])
        return exports.CANONICAL_ARTISTS[ALIASES[clean]];
    for (const [key, val] of Object.entries(exports.CANONICAL_ARTISTS)) {
        const keyNorm = key.toLowerCase().replace(/[^a-z0-9]/g, '');
        const nameNorm = val.name.toLowerCase().replace(/[^a-z0-9]/g, '');
        if (keyNorm === norm || nameNorm === norm)
            return val;
    }
    for (const [aliasKey, targetKey] of Object.entries(ALIASES)) {
        const aliasNorm = aliasKey.toLowerCase().replace(/[^a-z0-9]/g, '');
        if (aliasNorm === norm && exports.CANONICAL_ARTISTS[targetKey]) {
            return exports.CANONICAL_ARTISTS[targetKey];
        }
    }
    return null;
}
/**
 * Splits compound artist strings into individual, canonical artists
 * Handles: "A, B & C", "A feat. B", "A with B", "A / B"
 */
function splitArtistString(rawArtist) {
    if (!rawArtist)
        return [];
    const parts = rawArtist
        .split(/\s*(?:,|&|\||\band\b|\bfeat\.?\b|\bft\.?\b|\bwith\b|\bvs\.?\b|\/|;|\s{2,})\s*/i)
        .map(p => p.trim())
        .filter(p => p.length > 0 && !/^(official|topic|various artists|vevo)$/i.test(p));
    const seen = new Set();
    const result = [];
    for (const p of parts) {
        const normalized = normalizeArtistName(p);
        const normKey = normalized.toLowerCase().trim();
        if (!seen.has(normKey)) {
            seen.add(normKey);
            result.push(normalized);
        }
    }
    return result.length > 0 ? result : [normalizeArtistName(rawArtist)];
}
function normalizeArtistName(name) {
    if (!name)
        return "Unknown Artist";
    let cleanInput = name.trim();
    if (/[\u0900-\u0D7F]/.test(cleanInput)) {
        cleanInput = (0, indic_transliterator_js_1.transliterateTextRuleBased)(cleanInput);
    }
    let normalized = cleanInput.toLowerCase().trim();
    // Check aliases first (direct match)
    if (ALIASES[normalized]) {
        return exports.CANONICAL_ARTISTS[ALIASES[normalized]].name;
    }
    // Secondary cleanup
    const cleanName = normalized.replace(/,.*$/, "").replace(/&.*$/, "").replace(/\s+feat\..*$/i, "").trim();
    if (ALIASES[cleanName]) {
        return exports.CANONICAL_ARTISTS[ALIASES[cleanName]].name;
    }
    // Check if it matches a canonical artist (Fuzzy search)
    for (const key in exports.CANONICAL_ARTISTS) {
        if (normalized.includes(key) || key.includes(normalized)) {
            // Only return if it's a reasonably close match (length check)
            if (Math.abs(normalized.length - key.length) < 6) {
                return exports.CANONICAL_ARTISTS[key].name;
            }
        }
    }
    return name.trim();
}
/**
 * Checks if an artist name is a dummy identifier or purely numeric (e.g., "itunes artist 480976476" or "480976476")
 */
function isFakeOrNumericArtistName(name) {
    if (!name)
        return true;
    const clean = name.trim().toLowerCase();
    if (/^(itunes\s*artist\s*\d+|\d+|unknown\s*artist|artist\s*\d+)$/i.test(clean))
        return true;
    if (/^\d{4,}$/.test(clean))
        return true;
    return false;
}
/**
 * Cleans and deduplicates track artists to top 1-3 genuine names (composers + singers).
 * Strips junk channels, record labels, YouTube descriptions, cast lists, etc.
 */
function cleanArtistNames(singers, music) {
    const parts = [];
    if (music && music.trim()) {
        parts.push(...music.split(/[,\/&|;]/).map(s => s.trim()));
    }
    if (singers && singers.trim()) {
        parts.push(...singers.split(/[,\/&|;]/).map(s => s.trim()));
    }
    const clean = [];
    const seen = new Set();
    for (const p of parts) {
        let norm = p.replace(/^[\s,;&/|•·\-–—]+|[\s,;&/|•·\-–—]+$/g, '').replace(/\s+/g, ' ').trim();
        if (!norm)
            continue;
        if (/[\u0900-\u0D7F]/.test(norm)) {
            norm = (0, indic_transliterator_js_1.transliterateTextRuleBased)(norm);
        }
        // Drop labels, metadata keywords, editors, etc.
        if (/music|records|audio|t-series|sony|speed|entertainment|channel|editor|soundtrack|vevo|topic|official/i.test(norm))
            continue;
        // Strip trailing parens like "(Singer)" or "[Composer]"
        norm = norm.replace(/\s*[\(\[].*?[\)\]]/g, '').trim();
        if (!norm || isFakeOrNumericArtistName(norm))
            continue;
        const normalized = normalizeArtistName(norm);
        const lower = normalized.toLowerCase();
        if (!seen.has(lower)) {
            seen.add(lower);
            clean.push(normalized);
            if (clean.length >= 3)
                break; // Top 1-3 names only!
        }
    }
    return clean.length > 0 ? clean.join(', ') : (singers || music ? normalizeArtistName((singers || music)) : 'Various Artists');
}
