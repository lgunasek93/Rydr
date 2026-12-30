# Rydr

An iPhone app for finding scenic, curvy roads and recording drives on them. It scores every nearby road by how much it bends, so the best ones rise to the top. Built with SwiftUI, SwiftData, MapKit and CoreMotion, with no third-party packages.

## Features

- **Find roads:** ranks nearby roads by curviness and shows them on a map
- **Featured routes:** 11 Arizona roads around Phoenix and Tucson
- **Road roulette:** picks a road at random to fit the time or distance you have
- **Drive recorder:** tracks route, distance and speed, even with the screen locked
- **Cockpit view:** live speed and G-forces, in portrait or landscape
- **Drive history:** replays each drive on a map with corner counts, badges and a shareable postcard
- **Garage:** keeps your vehicles and saved routes, with GPX import and export

## How road scoring works

1. Road shapes for the area come from OpenStreetMap through the Overpass API.
2. Each road is resampled into evenly spaced points, because the raw points are uneven and would distort the result.
3. The score is the total change in direction per kilometer. Very short roads and tight loops are filtered out.
4. Results are cached for a week, so places you have already searched still work offline.

The math is in `Rydr/Core/Geo`, and the thresholds are in `DiscoveryTuning.swift`.

## Privacy

There is no account and no server. Recorded drives stay on the phone. Searching for roads sends the search area to a public Overpass server.

## Run it

Open `Rydr.xcodeproj` in Xcode, choose your own team under Signing & Capabilities, and run. It targets iOS 17 and later. Recording a drive needs a real iPhone.

## Safety

Rydr is for scenic driving, not racing. The featured routes were generated from map data and have not been checked in person, so confirm closures and road conditions before you go.

## Credits

Road data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, available under the Open Database License.
