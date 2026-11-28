//
//  MemberSpaceTests.swift
//  iPiliTests
//
//  用户主页数据解析、按钮形态自适应、封面明暗染色算法与关系状态单元测试。
//

import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import iPili

struct MemberSpaceTests {

    @Test func spaceDataParsesCoreFieldsGuardChargeAndTabs() throws {
        let json = """
        {
          "relation": 0,
          "rel_special": 1,
          "default_tab": "video",
          "card": {
            "mid": "40149857",
            "name": "测试UP主",
            "face": "http://i0.hdslb.com/bfs/face/avatar.jpg",
            "fans": 20973000,
            "attention": 60,
            "sign": "用户签名信息",
            "level_info": { "current_level": 6, "identity": 2 },
            "vip": { "vipStatus": 1, "label": { "text": "年度大会员" } },
            "official_verify": { "role": 3, "type": 1, "splice_title": "官方认证机构" },
            "likes": { "like_num": 290000000 },
            "relation": { "is_follow": 1, "status": 2, "is_followed": 1 },
            "space_tag": [
              { "type": "location", "title": "IP属地：上海" }
            ]
          },
          "images": {
            "imgUrl": "http://i0.hdslb.com/bfs/space/banner_light.jpg",
            "night_imgurl": "https://i0.hdslb.com/bfs/space/banner_dark.jpg"
          },
          "guard": {
            "desc": "5人加入大航海",
            "item": [{ "face": "https://i0.hdslb.com/bfs/face/g1.jpg" }]
          },
          "elec": {
            "total": 5,
            "list": [{ "uname": "粉丝A", "avatar": "https://i0.hdslb.com/bfs/face/e1.jpg" }]
          },
          "archive": {
            "count": 12,
            "item": [
              {
                "title": "最新投稿视频",
                "bvid": "BV1xx411c7mD",
                "param": "170001",
                "cover": "http://i0.hdslb.com/bfs/archive/c1.jpg",
                "duration": 185,
                "play": 52000,
                "danmaku": 320
              }
            ]
          },
          "ugc_season": { "count": 2 },
          "tab2": [
            { "title": "主页", "param": "home" },
            { "title": "动态", "param": "dynamic" },
            {
              "title": "投稿",
              "param": "contribute",
              "items": [
                { "title": "视频", "param": "video" },
                { "title": "音频", "param": "audio" }
              ]
            }
          ]
        }
        """
        let raw = try JSONDecoder().decode(BiliJSON.self, from: Data(json.utf8))
        let space = MemberService.parseSpaceData(raw, fallbackMID: 40149857)

        #expect(space.mid == 40149857)
        #expect(space.name == "测试UP主")
        #expect(space.fansCount == 20_973_000)
        #expect(space.attentionCount == 60)
        #expect(space.likeCount == 290_000_000)
        #expect(space.level == 6)
        #expect(space.isSeniorMember)
        #expect(space.isVIP)
        #expect(space.officialVerify == .organizationBlue)
        #expect(space.ipLocationText == "IP属地：上海")
        #expect(space.guardCount == 5)
        #expect(space.chargeCount == 5)
        #expect(space.relation == .special)
        #expect(space.isFollowedByTarget)
        #expect(space.hasPlayableContent)
        #expect(space.latestPlayableVideo?.bvid == "BV1xx411c7mD")
        #expect(space.defaultTabParam == "contribute")
        #expect(space.hasSeasonOrSeries)
        #expect(space.tabs.contains(where: { $0.param == "season_series" }))
    }

    @Test func userWithoutPlayableContentHidesLatestVideoAndExpandsFollowButton() throws {
        let json = """
        {
          "relation": 0,
          "card": {
            "mid": "998877",
            "name": "纯观众用户",
            "fans": 3,
            "attention": 120,
            "sign": "只看视频不投稿",
            "likes": { "like_num": 0 }
          },
          "archive": { "count": 0, "item": [] },
          "audios": { "count": 0, "item": [] },
          "tab2": [
            { "title": "主页", "param": "home" },
            { "title": "动态", "param": "dynamic" }
          ]
        }
        """
        let raw = try JSONDecoder().decode(BiliJSON.self, from: Data(json.utf8))
        let space = MemberService.parseSpaceData(raw, fallbackMID: 998877)

        #expect(!space.hasPlayableContent)
        #expect(space.latestPlayableVideo == nil)
        #expect(space.latestPlayableAudio == nil)
        // 空主页 tab 应自动过滤（对齐 PiliPlus）
        #expect(!space.tabs.contains(where: { $0.param == "home" }))
        #expect(space.tabs.first?.param == "dynamic")
    }

    @Test func audioOnlyCreatorCountsAsPlayableContent() throws {
        let json = """
        {
          "card": { "mid": "776655", "name": "音乐UP" },
          "archive": { "count": 0, "item": [] },
          "audios": {
            "count": 2,
            "item": [{ "id": 12345, "uid": 776655, "title": "原创曲目" }]
          }
        }
        """
        let raw = try JSONDecoder().decode(BiliJSON.self, from: Data(json.utf8))
        let space = MemberService.parseSpaceData(raw, fallbackMID: 776655)

        #expect(space.hasPlayableContent)
        #expect(space.latestPlayableVideo == nil)
        #expect(space.latestPlayableAudio?.id == 12345)
    }

    @Test func coverLuminanceDeterminesLightOrDarkThemeLikeAppleMusic() {
        let pastelPurple = makeSolidCGImage(r: 232, g: 215, b: 250)
        let darkForest = makeSolidCGImage(r: 28, g: 34, b: 30)

        let lightSample = CoverColorExtractor.analyze(cgImage: pastelPurple)
        let darkSample = CoverColorExtractor.analyze(cgImage: darkForest)

        #expect(lightSample != nil)
        #expect(darkSample != nil)
        #expect(lightSample?.isLightCover == true)
        #expect(darkSample?.isLightCover == false)

        let lightPalette = MemberThemePalette.fromSample(lightSample!)
        let darkPalette = MemberThemePalette.fromSample(darkSample!)
        #expect(lightPalette.colorScheme == .light)
        #expect(darkPalette.colorScheme == .dark)
    }

    @Test func neutralCoverWithTinyGreenAccentStaysNeutral() {
        // 97% 纯深灰 + 3% 高饱和绿点，不应被劫持成绿色背景
        let img = makeNeutralWithCornerAccentCGImage(base: (34, 34, 36), accent: (30, 230, 60))
        let sample = CoverColorExtractor.analyze(cgImage: img)
        #expect(sample != nil)
        #expect(sample!.isLightCover == false)
        #expect(sample!.saturation < 0.05)
    }

    @Test func relationStateMapsFollowSpecialMutualAndBlockCorrectly() {
        #expect(MemberRelationState(rawRelation: 0).primaryLabel == "关注")
        #expect(!MemberRelationState(rawRelation: 0).isFollowing)
        #expect(MemberRelationState(rawRelation: 2).isFollowing)
        #expect(MemberRelationState(rawRelation: 2, isSpecial: true) == .special)
        #expect(MemberRelationState(rawRelation: 6) == .mutual)
        #expect(MemberRelationState(rawRelation: 128).isBlocked)
        #expect(MemberRelationState(rawRelation: 128).primaryLabel == "移除黑名单")
    }

    private func makeSolidCGImage(r: UInt8, g: UInt8, b: UInt8) -> CGImage {
        let width = 16
        let height = 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            pixels[i * 4] = r
            pixels[i * 4 + 1] = g
            pixels[i * 4 + 2] = b
            pixels[i * 4 + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        return ctx.makeImage()!
    }

    private func makeNeutralWithCornerAccentCGImage(
        base: (UInt8, UInt8, UInt8),
        accent: (UInt8, UInt8, UInt8)
    ) -> CGImage {
        let width = 36
        let height = 36
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let isAccent = (x < 6 && y < 6) // 36 / 1296 ≈ 2.8%
                let rgb = isAccent ? accent : base
                pixels[idx] = rgb.0
                pixels[idx + 1] = rgb.1
                pixels[idx + 2] = rgb.2
                pixels[idx + 3] = 255
            }
        }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        return ctx.makeImage()!
    }
}
