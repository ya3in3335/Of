import asyncio, edge_tts

TEXT = """فاتورة في اليد... واسم زبون. وين يسكن؟ شحال من مكالمة باش تلقى الطريق؟

أوتيفور يحلّها.

كتب الاسم، ولا رقم الزبون... يبان لك في ثانية: التيليفون، الواتساب، وبلاصتو بالضبط على الخريطة.

والطريق مرسوم من وين راك حتى لعندو — في التطبيق، بلا ما تخرج منّو.

وانت، من مكتبك، تشوف كلش: شحال من زبون عندك، شكون زادو، وشكون عندو الحق يدخل أصلا.

كل عامل يخرج وهو عارف وين رايح. بلا مكالمات، بلا عناوين غالطة، بلا زبون يستنّى.

أوتيفور. زبائنك كاملهم... في جيب العامل."""

async def main():
    vm = await edge_tts.VoicesManager.create()
    dz = [v for v in vm.voices if v["Locale"].startswith("ar-DZ") and v["Gender"] == "Male"]
    allar = [v for v in vm.voices if v["Locale"].startswith("ar-") and v["Gender"] == "Male"]
    print("ar-DZ male:", [v["ShortName"] for v in dz])
    print("ar male:", [v["ShortName"] for v in allar][:12])
    picks = ([dz[0]["ShortName"]] if dz else []) + ["ar-EG-ShakirNeural", "ar-SA-HamedNeural"]
    for i, name in enumerate(dict.fromkeys(picks)):
        try:
            c = edge_tts.Communicate(TEXT, name, rate="-6%", pitch="-2Hz")
            await c.save("vo_%d_%s.mp3" % (i, name))
            print("saved", name)
        except Exception as e:
            print("failed", name, e)

asyncio.run(main())
