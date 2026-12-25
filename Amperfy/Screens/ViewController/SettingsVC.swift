import Foundation
import UIKit
import AmperfyKit

class SettingsVC: UITableViewController {
    
    var appDelegate: AppDelegate!
    
    @IBOutlet weak var versionLabel: UILabel!
    @IBOutlet weak var buildNumberLabel: UILabel!
    @IBOutlet weak var offlineModeSwitch: UISwitch!
    
    override func viewDidLoad() {
        super.viewDidLoad()
        appDelegate = (UIApplication.shared.delegate as! AppDelegate)
        
        versionLabel.text = AppDelegate.version
        buildNumberLabel.text = AppDelegate.buildNumber
    }
    
    override func viewWillAppear(_ animated: Bool) {
        appDelegate.userStatistics.visited(.settings)
        offlineModeSwitch.isOn = appDelegate.persistentStorage.settings.isOfflineMode
    }
    
    @IBAction func triggeredOfflineModeSwitch(_ sender: Any) {
        appDelegate.persistentStorage.settings.isOfflineMode = offlineModeSwitch.isOn
        appDelegate.player.isOfflineMode = offlineModeSwitch.isOn
        if !offlineModeSwitch.isOn {
            appDelegate.backgroundLibrarySyncer.start()
            appDelegate.scrobbleSyncer.start()
            appDelegate.playableDownloadManager.start()
            appDelegate.artworkDownloadManager.start()
        } else {
            appDelegate.playableDownloadManager.suspend()
            appDelegate.artworkDownloadManager.suspend()
            appDelegate.backgroundLibrarySyncer.stop()
        }
    }
    
    @IBAction func resetAppPressed(_ sender: Any) {
        let alert = UIAlertController(title: "Reset app data", message: "Are you sure to reset app data?", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Yes", style: .destructive , handler: { _ in
            self.appDelegate.player.stop()
            self.appDelegate.window?.isUserInteractionEnabled = false
            // Running syncs may still wait for the server: nothing may write into the emptied library afterwards
            DispatchQueue.global(qos: .userInitiated).async {
                self.appDelegate.scrobbleSyncer.stopAndWait()
                self.appDelegate.backgroundLibrarySyncer.stopAndWait()
                self.appDelegate.artworkDownloadManager.stopAndWait()
                self.appDelegate.playableDownloadManager.stopAndWait()
                DispatchQueue.main.async {
                    self.appDelegate.window?.isUserInteractionEnabled = true
                    self.resetApp()
                }
            }
        }))
        alert.addAction(UIAlertAction(title: "No", style: .default , handler: nil))
        alert.pruneNegativeWidthConstraintsToAvoidFalseConstraintWarnings()
        self.present(alert, animated: true)
    }
    
    private func resetApp() {
        appDelegate.persistentStorage.context.reset()
        appDelegate.persistentStorage.loginCredentials = nil
        appDelegate.library.cleanStorage()
        appDelegate.persistentStorage.isLibrarySyncInfoReadByUser = false
        appDelegate.persistentStorage.isLibrarySynced = false
        deleteViewControllerCaches()
        appDelegate.reinit()
        performSegue(withIdentifier: Segues.toLogin.rawValue, sender: nil)
    }
    
    private func deleteViewControllerCaches() {
        ArtistFetchedResultsController.deleteCache()
        AlbumFetchedResultsController.deleteCache()
        SongsFetchedResultsController.deleteCache()
        GenreFetchedResultsController.deleteCache()
        PlaylistSelectorFetchedResultsController.deleteCache()
        MusicFolderFetchedResultsController.deleteCache()
        PodcastFetchedResultsController.deleteCache() // dormant podcast data may still be cached
    }
    
}
