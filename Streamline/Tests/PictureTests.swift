import Foundation

@main enum PictureTests {
    @MainActor static func main() async throws {
        typealias Pack = PictureCatalogue
        let turtleneck = Pack.Art(file:"spy.jpg",url:nil,frame:[-0.725,-0.035,2.84444,1.6],label:"Turtleneck")
        let archer = Pack.Title(id:"tt1486217",title:"Archer",cover:"cast-poster.jpg",image:nil,cast:[
            Pack.Character(name:"Sterling Archer",looks:["spy"])
        ])
        var pack = Pack(art:["spy":turtleneck],collections:[archer])
        let cdn = URL(string:"https://static.tvmaze.com/uploads/images/original_untouched/124/311408.jpg")!
        let still = Pack.Art(file:nil,url:cdn,frame:[-0.7,0,2.35,1.32],label:"Moonlight")
        let hunter = Pack.Title(id:"tt2098220",title:"Hunter × Hunter",cover:nil,image:cdn,cast:[
            Pack.Character(name:"Killua",looks:["hunter1","bad"])
        ])
        let feed = Pack(art:["hunter1":still,"bad":turtleneck,"spy":still],collections:[hunter])
        pack.extend(with:feed)
        pack.extend(with:feed)
        precondition(pack.art.count == 2 && pack.art["spy"]?.file == "spy.jpg")
        precondition(pack.collections.count == 2 && pack.collections[1].cast.first?.looks == ["hunter1"])
        precondition(pack.picks(current:"",watched:[hunter.id]).first?.id == "hunter1")
        precondition(pack.picks(current:"spy",watched:[hunter.id]).map(\.id) == ["spy","hunter1"])
        if CommandLine.arguments.count == 3 {
            let files = try CommandLine.arguments.dropFirst().map {
                try JSONDecoder().decode(Pack.self,from:Data(contentsOf:URL(fileURLWithPath:$0)))
            }
            var full = files[0]
            full.extend(with:files[1])
            let count = full.art.count
            full.extend(with:files[1])
            precondition(full.art.count == count && full.art.values.allSatisfy(\.valid))
            precondition(Set(full.collections.flatMap(\.cast).flatMap(\.looks)) == Set(full.art.keys))
            for key in full.art.keys {
                precondition(full.picks(current:key,watched:[]).first?.looks.contains(key) == true)
            }
            print("Verified \(count) portraits across \(full.collections.count) titles")
        }
        if CommandLine.arguments.count == 3 && ProcessInfo.processInfo.environment["PICTURE_TEST_LIVE"] == "1" {
            let home = try JSONDecoder().decode(Pack.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
            let suite = "test.gallery." + UUID().uuidString
            let defaults = UserDefaults(suiteName:suite)!
            defer { defaults.removePersistentDomain(forName:suite) }
            // Dedicated probe shared with the TV diagnostics. Never use a member's profile.
            let probe = "qa-gallery-sync"
            let apple = PictureSync(defaults:defaults)
            let other = PictureSync(defaults:defaults)
            await apple.reconcile(local:"apple",viewer:probe,catalogue:home)
            await other.reconcile(local:"other",viewer:probe,catalogue:home)
            guard let first = defaults.string(forKey:"apple"), !first.isEmpty else { throw URLError(.badServerResponse) }
            print("Received test choice",first)
            let next = first == "cap" ? "mask" : "cap"
            other.queue(local:"other",choice:next)
            await other.reconcile(local:"other",viewer:probe,catalogue:home)
            apple.queue(local:"apple",choice:"cast0")
            await apple.reconcile(local:"apple",viewer:probe,catalogue:home)
            precondition(defaults.string(forKey:"apple") == next && defaults.object(forKey:"apple.edit") == nil)
            apple.queue(local:"apple",choice:"mask")
            await apple.reconcile(local:"apple",viewer:probe,catalogue:home)
            await other.reconcile(local:"other",viewer:probe,catalogue:home)
            precondition(defaults.string(forKey:"other") == "mask")
            print("Live picture write, refresh and late offline edit passed")
        }
        print("Profile choices, local ranking and additive updates passed")
    }
}
