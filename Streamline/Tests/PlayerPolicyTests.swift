import Foundation
@main struct PlayerPolicyTests {
    static var count = 0
    static func check(_ value:@autoclosure ()->Bool,_ label:String) { count += 1; if !value() { fatalError("FAIL: \(label)") } }
    static func main() {
        check(!PlayerOrientationPolicy.isLarge(CGSize(width:390,height:844)),"folded phone portrait keeps orientation lock")
        check(!PlayerOrientationPolicy.isLarge(CGSize(width:844,height:390)),"folded phone landscape keeps orientation lock")
        check(!PlayerOrientationPolicy.isLarge(CGSize(width:440,height:956)),"Pro Max keeps orientation lock")
        check(PlayerOrientationPolicy.isLarge(CGSize(width:669,height:951)),"unfolded Duo portrait releases orientation lock")
        check(PlayerOrientationPolicy.isLarge(CGSize(width:951,height:669)),"unfolded Duo landscape releases orientation lock")
        check(PlayerOrientationPolicy.isLarge(CGSize(width:1024,height:1366)),"iPad releases orientation lock")
        check(PlayerOrientationPolicy.isLarge(CGSize(width:600,height:800)),"600 point boundary is large")
        check(!PlayerOrientationPolicy.isLarge(CGSize(width:800,height:599)),"short side below 600 stays small")
        let show = MediaItem(id:"show",type:"series",name:"Show")
        let anime = MediaItem(id:"anime",type:"anime",name:"Anime")
        func entry(_ media:MediaItem,_ episode:String,_ seconds:Double,_ date:Double,_ duration:Double = 100) -> WatchEntry {
            WatchEntry(id:episode,item:media,videoID:episode,label:episode,seconds:seconds,duration:duration,updated:Date(timeIntervalSince1970:date))
        }
        let old = entry(show,"show:1:1",40,1), latest = entry(show,"show:1:2",50,3)
        let other = entry(anime,"anime:1:1",20,2)
        check(ContinueWatchingPolicy.entries([old,other,latest]).map(\.id) == [latest.id,other.id],"latest per show, chronological despite unordered input")
        check(ContinueWatchingPolicy.entries([old,entry(show,"show:1:2",100,3)]).isEmpty,"completed latest does not resurrect old episode")
        check(ContinueWatchingPolicy.entries([old,entry(show,"show:1:2",0,3)]).first?.id == old.id,"opening unwatched episode preserves actual last watch")
        check(ContinueWatchingPolicy.entries([latest,entry(show,"show:1:1",10,4)]).first?.videoID == old.videoID,"rewatching earlier episode wins by timestamp")
        check(ContinueWatchingPolicy.entries([entry(show,"unknown",10,4,0)]).count == 1,"unknown duration retained")
        check(ContinueWatchingPolicy.entries([entry(show,"finished",95,4)]).isEmpty,"95 percent completion boundary")
        check(ContinueWatchingPolicy.entries([entry(MediaItem(id:"local:test",name:"File"),"local",20,4)]).isEmpty,"existing local exclusion retained")
        // Wrong-episode files from season packs (real JoJo tt2359704:2:12 results, Oct 30).
        func file(_ name:String) -> MediaStream { MediaStream(name:"AIO",title:"pack",url:"https://example.org/"+UUID().uuidString,behaviorHints:StreamHints(filename:name)) }
        let right = ["JoJo's Bizarre Adventure (2012) S02E12 The Empress.mkv","[Some-Stuffs]_Jojo's_Bizarre_Adventure_Stardust_Crusaders_12v2_(1920x1080_Blu-Ray_FLAC).mkv","[Reaktor] JoJo's Bizarre Adventure - Stardust Crusaders S01 - E12 [1080p][x265][10-bit].mkv","[anti-raws]JoJo no Kimyou na Bouken Stardust Crusaders ep.12[BDRemux].mkv","[HorribleSubs] JoJo's Bizarre Adventure - Stardust Crusaders - 12 [1080p].mkv","Episode 12 - The Empress.mkv","[inid4c] JoJo's Bizarre Adventure - Stardust Crusaders 12 (BD 1080p FLAC) [CD7F51DE].mkv","[Ryuuga] - Jojo's Bizarre Adventure  Stardust Crusaders - 12 - The Empress [1080P].mkv","jojos.bizarre.adventure.s02e12.multi.1080p.web.x264-amb3r.mkv","[NoobSubs] JoJo's Bizarre Adventure Stardust Crusaders 12 (1080p Blu-ray 8bit AAC).mp4"]
        let wrong = ["[Some-Stuffs] Jojo's Bizarre Adventure Stone Ocean 38 (1920x1080 Blu-Ray Opus) v2 [9F478925].mkv","38 - The Gatekeeper of Hell; Pet Shop, Part 1.mkv","Show S02E13 1080p.mkv"]
        for name in right { check(EpisodeMatchPolicy.verdict(file(name),season:2,episode:12,episodeTitle:"Empress") != .mismatch,"right episode kept: "+name) }
        for name in wrong { check(EpisodeMatchPolicy.verdict(file(name),season:2,episode:12,episodeTitle:"Empress") == .mismatch,"wrong episode demoted: "+name) }
        check(EpisodeMatchPolicy.verdict(file("Movie 2019 1080p BluRay.mkv"),season:2,episode:12) == .unknown,"no episode marker stays unknown")
        let mixed = [file(wrong[0]),file(wrong[1]),file(right[0]),file("Unlabelled 1080p.mkv")]
        check(EpisodeMatchPolicy.ordered(mixed,videoID:"tt2359704:2:12").map(\.id) == [mixed[2],mixed[3],mixed[0],mixed[1]].map(\.id),"matches, then unknown, then wrong episodes")
        check(EpisodeMatchPolicy.ordered(mixed,videoID:"tt0086250") .map(\.id) == mixed.map(\.id),"movies untouched")
        let movie = MediaItem(id:"show",name:"Movie sharing catalog ID")
        check(ContinueWatchingPolicy.entries([latest,entry(movie,"movie",30,4)]).count == 2,"media types cannot collide")
        check(ContinueWatchingPolicy.entries([]).isEmpty,"empty history")
        let finishedLatest = entry(show,"show:1:2",100,3)
        check(ContinueWatchingPolicy.entriesWithUpNext([old,finishedLatest]).map(\.id) == [finishedLatest.id],"finished series stays as up next, old episode not resurrected")
        check(ContinueWatchingPolicy.finished(finishedLatest) && !ContinueWatchingPolicy.finished(latest),"finished boundary matches shelf")
        check(ContinueWatchingPolicy.entriesWithUpNext([entry(movie,"movie",100,4)]).isEmpty,"finished movie leaves up next")
        check(ContinueWatchingPolicy.entriesWithUpNext([entry(show,"show:1:3",0,5),finishedLatest]).first?.id == finishedLatest.id,"opening an unwatched episode keeps the finished one")
        check([old,latest].count == 2 && old.seconds == 40,"history remains intact")
        for ext in ["mp4","mov","m4v","m3u8"] { check(PlaybackEnginePolicy.prefersNative(url:URL(string:"https://example.org/video.\(ext)")!,filename:nil),"native \(ext)") }
        check(!PlaybackEnginePolicy.prefersNative(url:URL(string:"https://example.org/video.mkv")!,filename:nil),"Matroska VLC compatibility")
        check(PlaybackEnginePolicy.prefersNative(url:URL(string:"https://example.org/signed/123")!,filename:"Show.MP4"),"extensionless provider filename")
        check(!PlaybackEnginePolicy.prefersNative(url:URL(string:"https://example.org/file.mp4")!,filename:"Show.mkv"),"provider filename takes priority")
        check(!PlaybackEnginePolicy.prefersNative(url:URL(string:"https://example.org/signed/123")!,filename:nil),"unknown containers retain existing engine")
        let suite = "BlackBox.Playback." + UUID().uuidString
        let preferences = UserDefaults(suiteName:suite)!
        defer {preferences.removePersistentDomain(forName:suite)}
        let memory = PlaybackMemory(scope:"first",series:"tt1486217",defaults:preferences)
        let secondViewer = PlaybackMemory(scope:"second",series:"tt1486217",defaults:preferences)
        let otherShow = PlaybackMemory(scope:"first",series:"tt0373732",defaults:preferences)
        var sample=PlaybackSample()
        check(!sample.observe(930,playing:true,audio:true),"resume position does not establish success")
        check(!sample.observe(1100,playing:true,audio:true),"seeking does not establish success")
        check(!sample.observe(1101,playing:true,audio:false),"missing audio resets source memory")
        for n in 0..<15 { check(!sample.observe(Double(n),playing:true,audio:true),"wait for sustained audio \(n)") }
        check(sample.observe(15,playing:true,audio:true),"sustained audio and advancing playback qualify")
        check(!sample.observe(16,playing:true,audio:true),"do not keep writing during playback")
        func archer(_ release:String,_ episode:Int,_ res:Int,token:String) -> MediaStream {
            MediaStream(name:"\(res)p English",url:"https://media.invalid/\(episode).mp4?sig=\(token)",
                        behaviorHints:StreamHints(bingeGroup:release,filename:"Archer.S10E0\(episode).\(res)p.mp4"))
        }
        let original=archer("release A",4,1080,token:"first-private")
        let rotated=archer("release A",5,1080,token:"second-private")
        let backup=archer("release B",5,720,token:"fallback")
        let queue=[backup,original,rotated]
        memory.remember(original,manual:true)
        memory.prefer("Japanese")
        memory.prefer("French",subtitle:true)
        check(memory.ordered(queue,videoID:"tt1486217:10:5").first==rotated,"fresh episode ahead of old signed link")
        check(memory.ordered(queue,videoID:"tt1486217:10:5").last==original,"remembered release never promotes wrong file")
        check(secondViewer.ordered([backup,rotated],videoID:"tt1486217:10:5").first==backup,"other viewer independent")
        check(otherShow.language==nil && secondViewer.subtitle==nil && memory.subtitle=="French","language preferences are scoped")
        let record=preferences.dictionary(forKey:memory.key) ?? [:]
        check(record["height"] as? Int == 1080 && !String(describing:record).contains("first-private") && !String(describing:record).contains("release A") && !String(describing:record).contains("media.invalid"),"signed links and names never persisted")
        func source(_ label:String) -> MediaStream { MediaStream(name:label,url:"https://example.org/" + UUID().uuidString,behaviorHints:StreamHints(filename:label + ".mkv")) }
        let av1 = source("2160p AV1"), hevc = source("2160p HEVC"), hd = source("1080p x264"), unknown = source("2160p")
        check(PlaybackEfficiencyPolicy.candidates([av1,hevc,hd]).map(\.id) == [hd,hevc,av1].map(\.id),"HD preferred to measured costly VLC 4K while retaining every fallback")
        check(PlaybackEfficiencyPolicy.candidates([unknown,hd]).first?.id == hd.id,"unknown 4K does not outrank efficient HD")
        check(PlaybackEfficiencyPolicy.candidates([av1]).first?.id == av1.id,"manual source retained")
        check(PlaybackEfficiencyPolicy.risk(source("1080p Hi10 x264")) == 2,"Hi10 cannot masquerade as efficient H264")
        check(PlaybackEfficiencyPolicy.risk(MediaStream(name:"2160p AV1",url:"https://example.org/movie.mp4")) == 0,"native AV1 hardware path retained")
        func file(_ label:String,_ ext:String) -> MediaStream { MediaStream(name:label,url:"https://example.org/" + UUID().uuidString,behaviorHints:StreamHints(filename:label + "." + ext)) }
        let mkv1080 = file("1080p x264","mkv"), mp41080 = file("1080p x264","mp4"), mp4720 = file("720p x264","mp4"), mkvUnknown = file("WEB-DL","mkv")
        check(PlaybackEfficiencyPolicy.candidates([mkv1080,mp41080]).map(\.id) == [mp41080,mkv1080].map(\.id),"same-resolution native file leads for PiP")
        check(PlaybackEfficiencyPolicy.candidates([mkv1080,mp4720]).first?.id == mkv1080.id,"lower-resolution native file does not outrank HD")
        check(PlaybackEfficiencyPolicy.candidates([mkvUnknown,mp41080]).first?.id == mkvUnknown.id,"unknown resolution keeps provider order")
        check(PlaybackEfficiencyPolicy.candidates([hd,mp41080,mkv1080]).map(\.id) == [mp41080,hd,mkv1080].map(\.id),"only one native file is promoted; others keep order")
        // Oct 16 Archer S3E4: a 100 MB "1080p" .m4v was promoted over the correct files and played another episode.
        func labelled(_ name:String,_ ext:String) -> MediaStream { MediaStream(name:name,url:"https://example.org/" + UUID().uuidString,behaviorHints:StreamHints(filename:"Archer." + ext)) }
        let uhd = labelled("2160p BluRay | 688 MB · HEVC","mkv"), fhd = labelled("1080p | 412 MB · x264","mkv"), tiny = labelled("1080p | 100 MB · HEVC","m4v")
        check(PlaybackEfficiencyPolicy.candidates([uhd,fhd,tiny]).first?.id == fhd.id,"iPhone never promotes a native file far smaller than the leader")
        check(PlaybackEfficiencyPolicy.candidates([uhd,fhd,tiny],desktop:true).map(\.id) == [uhd,fhd,tiny].map(\.id),"Mac keeps provider order for hardware-decodable files")
        check(PlaybackEfficiencyPolicy.candidates([labelled("2160p AV1","mkv"),uhd],desktop:true).first?.id == uhd.id,"Mac still demotes software-only AV1")
        let fair = labelled("1080p | 380 MB · x264","mp4")
        check(PlaybackEfficiencyPolicy.candidates([fhd,fair]).first?.id == fair.id,"comparable-size native file still leads for PiP")
        // Oct 23 The Eminence in Shadow: Milan re-picked the English / Japanese source every episode.
        func torrent(_ title:String) -> MediaStream { MediaStream(name:"Torrentio",title:title,url:"https://example.org/" + UUID().uuidString) }
        let jp = torrent("2160p WEB-DL | 1.05 GB · Japanese / Russian / Chinese"), jpOnly = torrent("1080p | 1.45 GB · Japanese")
        let dual = torrent("1080p BluRay | 634 MB · English / Japanese"), plain = torrent("720p | 737 MB")
        check(AudioLanguagePolicy.ordered([jp,jpOnly,dual,plain],language:"English").map(\.id) == [dual,jp,jpOnly,plain].map(\.id),"remembered dub puts English sources first, rest keep order")
        check(AudioLanguagePolicy.ordered([dual,plain,jpOnly],language:"Japanese").map(\.id) == [dual,jpOnly,plain].map(\.id),"remembered original keeps Japanese sources ahead of unlabelled")
        // Nov 1 Haikyuu S2E25: Japanese audio picked a Japanese / French release with only French subtitles.
        let jpFrench = torrent("1080p BluRay | 337 MB · Japanese / French"), jpEnglish = torrent("1080p BluRay | 2.01 GB · English / Japanese")
        check(AudioLanguagePolicy.ordered([jpFrench,plain,jpEnglish],language:"Japanese").map(\.id) == [jpEnglish,jpFrench,plain].map(\.id),"original audio prefers sources that also carry English")
        check(AudioLanguagePolicy.englishFirst([jpFrench,plain,jpEnglish]).map(\.id) == [plain,jpEnglish,jpFrench].map(\.id) && AudioLanguagePolicy.englishFirst([jpOnly,dual]).map(\.id) == [jpOnly,dual].map(\.id),"releases with only other-language subtitles wait; Japanese-only keeps its place")
        check(SubtitlePolicy.priority("Full Subs (Official Subs)") < SubtitlePolicy.priority("Signs and Songs(Official Subs)") && SubtitlePolicy.priority("Full Subtitles [Commie]") < SubtitlePolicy.priority("Signs/Songs [Commie]"),"full dialogue subtitles beat signs and songs")
        check(AudioLanguagePolicy.sourceLanguage(jpOnly) == "Japanese" && AudioLanguagePolicy.sourceLanguage(dual) == nil,"dual-audio source waits for the playing track")
        check(AudioLanguagePolicy.sourceLanguage(torrent("[SubsPlease] Show - 03 (Dual Audio)")) == nil && AudioLanguagePolicy.languages(torrent("Show S01E03 English Dub 1080p")).contains("English"),"dub keywords count as English")
        check(AudioLanguagePolicy.trackIndex(["Track 1 - [Japanese]","Track 2 - [English]"],language:"English") == 1,"VLC track names match")
        check(AudioLanguagePolicy.trackIndex(["jpn","eng"],language:"English") == 1 && AudioLanguagePolicy.trackLanguage("Commentary - [English]") == nil,"codes match, commentary ignored")
        check(AudioLanguagePolicy.trackLanguage("Track 1 - [Kenyan Swahili]") == nil,"unknown language is not guessed")
        check(AudioLanguagePolicy.showID(item:nil,videoID:"tt14115938:1:3") == "tt14115938" && AudioLanguagePolicy.showID(item:nil,videoID:"kitsu:41370:3") == "kitsu:41370","show ID from episode ID")
        check(AudioLanguagePolicy.showID(item:MediaItem(id:"local:x",name:"File"),videoID:"x") == nil,"imported files have no show")
        let defaults = UserDefaults(suiteName:"blackbox-tests-\(UUID().uuidString)")!
        AudioLanguagePolicy.save("English",for:"tt14115938",defaults:defaults)
        check(AudioLanguagePolicy.saved(for:"tt14115938",defaults:defaults) == "English" && AudioLanguagePolicy.saved(for:"tt1",defaults:defaults) == nil,"choice is stored per show")
        print("PASS: \(count) player policy checks")
    }
}
