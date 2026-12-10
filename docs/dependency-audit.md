# Dependency and service audit

The zero-backend addendum governs the shipping architecture. The app opens, edits, renders and exports without an account or a network connection. Storage and notification APIs are invoked by the device. An external Files provider is opened only when the user picks it.

| Dependency | Purpose and execution | Requirement and cost | Data or dependency outside the device | If unavailable |
| --- | --- | --- | --- | --- |
| Flutter, Material UI, flutter_svg, intl, path, uuid | UI, vector chibi rendering, formatting and identifiers, local | Required, open-source, no billing account | None | App uses these bundled libraries |
| sqflite, path_provider | SQLite and app-private files, local | Required, open-source, no billing account | None | App needs functioning OS storage |
| cryptography, archive | Local AES-GCM and export/import archives | Required, open-source, no billing account | None | Export/import requires these bundled libraries |
| flutter_secure_storage | Native Keychain and encrypted Android key storage | Required, open-source, no billing account | None | App needs OS credential storage to open its vault |
| local_auth | Device credential or biometric authentication for optional app lock | Optional OS API, no billing account | None | Device settings can enable screen lock. Unavailable or cancelled authentication keeps an already-locked app covered. |
| camera, image_picker, image, video_player, Media3, AVFoundation | Capture, thumbnails, video playback and compression | Optional features, open-source libraries or OS APIs, no service fees | System picker can present a user's provider files on explicit selection | Text entries, manual editing and available original formats remain |
| app_links | OS URL dispatch | Optional, open-source, no billing account | None for custom scheme. Verified HTTPS association needs a domain | Open sections from the app |
| file_picker, share_plus | System document and share sheets | Optional, open-source, no billing account | Only the file the user selects or sends. The receiving app's own policies apply | Keep the app and archive files on one device |
| Google Drive, iCloud Drive and compatible Files providers | Store or transfer an encrypted Miyori file using the system document picker | Optional. Provider account or storage quota may apply to the user | The selected encrypted package and filename | Use Files on the device, AirDrop or another system share target |
| geolocator, url_launcher | Foreground location and explicit external links | Optional, open-source, no Miyori billing account | Coordinates remain local. An explicit external Maps action sends a destination/search to the chosen app | Enter distance/location manually and read in-app help |
| flutter_local_notifications, flutter_timezone, timezone | Reminders and local time zone database | Optional permissions, open-source with no service fees | None | Browse due items inside Miyori |
| WidgetKit, Android App Widgets, quick_actions | Home-screen widgets and launcher actions | Optional OS APIs, no usage fees | Small opt-in snapshots in OS shared storage | Use the app on unsupported launchers/OS versions |
| in_app_purchase, in_app_purchase_android, StoreKit 2 and Play Billing | Optional Plus purchase and restore | Optional runtime integration. Store enrollment, fees and commissions can apply | Store product and transaction state handled by the OS store. The Android release removes the direct internet permission inherited from Play Billing's transport dependency. No relationship data is provided to the store. | Free functions and existing content remain available |
| pdf | Journal export and relationship books built as PDF bytes on the device | Optional feature, open-source (Apache 2.0), no service fees | None. The user chooses where to send or save the file | Export single entries as images |
| record, audioplayers | Voice Diary and Voice of Love recording and playback with the OS microphone and media players | Optional features, open-source, no service fees. Recording asks for the microphone permission | None. Audio stays in app-private files unless the user exports or transfers it | Text and photo entries remain |
| flutter_test, flutter_lints, sqflite_common_ffi | Local QA and linting | Development only, no account or runtime costs | None | No release dependency |
| Supabase, Firebase and RevenueCat | Former backend and hosted billing integrations | Excluded from the release architecture | No runtime account, endpoint, token or key | Local features, system file transfers and OS-scheduled notifications cover supported alternatives |

