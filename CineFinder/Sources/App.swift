import UIKit
import AVKit
import SafariServices

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = UINavigationController(rootViewController: SearchViewController())
        w.overrideUserInterfaceStyle = .dark
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

struct Movie {
    let title: String
    let year: String?
    let url: URL
    let licence: String
}

protocol MovieSource {
    var name: String { get }
    func search(_ query: String, completion: @escaping ([Movie]) -> Void)
}

/// Internet Archive adapter. Only returns items with explicit Public Domain or
/// Creative Commons metadata; ambiguous rights are excluded.
final class InternetArchiveSource: MovieSource {
    let name = "Internet Archive"
    func search(_ query: String, completion: @escaping ([Movie]) -> Void) {
        var c = URLComponents(string: "https://archive.org/advancedsearch.php")!
        c.queryItems = [URLQueryItem(name:"q",value:"mediatype:movies AND title:\"\(query)\""),
                        URLQueryItem(name:"fl[]",value:"identifier"),URLQueryItem(name:"fl[]",value:"title"),
                        URLQueryItem(name:"fl[]",value:"year"),URLQueryItem(name:"rows",value:"15"),
                        URLQueryItem(name:"output",value:"json")]
        URLSession.shared.dataTask(with:c.url!) { data,_,_ in
            guard let data=data, let root=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
                  let response=root["response"] as? [String:Any], let docs=response["docs"] as? [[String:Any]] else {
                DispatchQueue.main.async { completion([]) }; return
            }
            let group=DispatchGroup(), lock=NSLock()
            var found=[Movie]()
            for doc in docs {
                guard let id=doc["identifier"] as? String else { continue }
                group.enter()
                self.metadata(id:id,doc:doc) { movie in
                    if let movie=movie { lock.lock(); found.append(movie); lock.unlock() }
                    group.leave()
                }
            }
            group.notify(queue:.main) { completion(found.sorted{$0.title < $1.title}) }
        }.resume()
    }
    private func metadata(id:String,doc:[String:Any],done:@escaping(Movie?)->Void) {
        let url=URL(string:"https://archive.org/metadata/\(id)")!
        URLSession.shared.dataTask(with:url) { data,_,_ in
            guard let data=data, let root=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
                  let meta=root["metadata"] as? [String:Any], let files=root["files"] as? [[String:Any]] else { done(nil); return }
            let rights=(meta["licenseurl"] as? String) ?? (meta["rights"] as? String) ?? ""
            let r=rights.lowercased()
            guard r.contains("public domain") || r.contains("publicdomain") || r.contains("creativecommons.org/licenses") || r.contains("creativecommons.org/publicdomain") else { done(nil); return }
            guard let f=files.first(where:{ (($0["name"] as? String)?.lowercased().hasSuffix(".mp4") ?? false) }),
                  let filename=f["name"] as? String, let encoded=filename.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed),
                  let playback=URL(string:"https://archive.org/download/\(id)/\(encoded)") else { done(nil); return }
            done(Movie(title:doc["title"] as? String ?? id,year:doc["year"].map{String(describing:$0)},url:playback,licence:rights))
        }.resume()
    }
}

struct OfficialSource {
    let name:String; let detail:String; let url:URL
}
let officialSources = [
    OfficialSource(name:"SVT Play",detail:"Swedish public-service streaming",url:URL(string:"https://www.svtplay.se/")!),
    OfficialSource(name:"ARTE",detail:"European films and documentaries",url:URL(string:"https://www.arte.tv/")!),
    OfficialSource(name:"Plex",detail:"Free ad-supported catalogue",url:URL(string:"https://www.plex.tv/watch-free/")!),
    OfficialSource(name:"Pluto TV",detail:"Free ad-supported channels",url:URL(string:"https://pluto.tv/")!),
    OfficialSource(name:"Internet Archive",detail:"Public-domain and openly licensed films",url:URL(string:"https://archive.org/details/movies")!)
]

final class SearchViewController: UIViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    let search=UISearchBar(), table=UITableView(frame:.zero,style:.insetGrouped)
    let source=InternetArchiveSource()
    var movies=[Movie]()
    override func viewDidLoad() {
        super.viewDidLoad(); title="CineFinder"; view.backgroundColor=UIColor(red:0.04,green:0.05,blue:0.07,alpha:1)
        navigationController?.navigationBar.prefersLargeTitles=true
        search.placeholder="Search free, openly licensed films"; search.delegate=self; search.searchBarStyle = .minimal; search.barStyle = .black
        table.dataSource=self; table.delegate=self; table.register(UITableViewCell.self,forCellReuseIdentifier:"movie")
        table.tableHeaderView=search; view.addSubview(table); table.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([table.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),table.leadingAnchor.constraint(equalTo:view.leadingAnchor),table.trailingAnchor.constraint(equalTo:view.trailingAnchor),table.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
        navigationItem.rightBarButtonItem=UIBarButtonItem(title:"Sources",style:.plain,target:self,action:#selector(sources))
        message("Search Internet Archive for openly licensed films. Sources lists official free services.")
    }
    func message(_ text:String?) {
        guard let text=text else { table.backgroundView=nil; return }
        let label=UILabel(); label.text=text; label.textColor = .secondaryLabel; label.textAlignment = .center; label.numberOfLines=0; table.backgroundView=label
    }
    func searchBarSearchButtonClicked(_ s:UISearchBar) {
        guard let q=s.text?.trimmingCharacters(in:.whitespacesAndNewlines), !q.isEmpty else{return}
        s.resignFirstResponder(); let spinner=UIActivityIndicatorView(style:.large); spinner.startAnimating(); table.backgroundView=spinner
        source.search(q) { [weak self] items in self?.movies=items; self?.message(items.isEmpty ? "No licensed playable results. Try another title." : nil); self?.table.reloadData() }
    }
    func tableView(_ t:UITableView,numberOfRowsInSection section:Int)->Int { movies.count }
    func tableView(_ t:UITableView,cellForRowAt i:IndexPath)->UITableViewCell {
        let cell=t.dequeueReusableCell(withIdentifier:"movie",for:i), m=movies[i.row]
        var c=cell.defaultContentConfiguration(); c.text=m.title; c.secondaryText=[m.year,m.licence].compactMap{$0}.joined(separator:" · "); c.image=UIImage(systemName:"film"); c.imageProperties.tintColor = .systemTeal; cell.contentConfiguration=c; cell.accessoryType = .disclosureIndicator; return cell
    }
    func tableView(_ t:UITableView,didSelectRowAt i:IndexPath) {
        t.deselectRow(at:i,animated:true); let m=movies[i.row], p=AVPlayerViewController(); p.title=m.title; p.player=AVPlayer(url:m.url)
        navigationController?.pushViewController(p,animated:true); p.player?.play()
    }
    @objc func sources() {
        let a=UIAlertController(title:"Official free services",message:"Availability varies by country.",preferredStyle:.actionSheet)
        officialSources.forEach { item in a.addAction(UIAlertAction(title:item.name,style:.default){ [weak self] _ in
            let detail=UIAlertController(title:item.name,message:item.detail,preferredStyle:.alert)
            detail.addAction(UIAlertAction(title:"Open official site",style:.default){ _ in self?.navigationController?.pushViewController(SFSafariViewController(url:item.url),animated:true) })
            detail.addAction(UIAlertAction(title:"Cancel",style:.cancel)); self?.present(detail,animated:true)
        }) }
        a.addAction(UIAlertAction(title:"Cancel",style:.cancel)); if let pop=a.popoverPresentationController { pop.barButtonItem=navigationItem.rightBarButtonItem }; present(a,animated:true)
    }
}
