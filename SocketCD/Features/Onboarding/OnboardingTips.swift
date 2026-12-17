//
//  OnboardingTips.swift
//  SocketCD
//
//  Created by Justin Risner on 11/17/25.
//

import TipKit

struct DashboardTip: Tip {
    var title: Text {
        Text("Welcome to the dashboard!")
    }
    
    var message: Text? {
        Text("Quickly add or update info with the circular quick action button on each card, or tap the card itself to go to that section of the app.")
    }
    
    var image: Image? {
        Image(systemName: "rectangle.3.group.fill")
    }
}
