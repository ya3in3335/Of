import asyncio, edge_tts

# one line per beat of the advertisement
LINES = [
 "فاتورة في اليد، واسم زبون. وين يسكن؟",
 "أوتيفور.",
 "كتب الاسم، يبان الزبون في ثانية: تيليفون، واتساب، وموقع.",
 "والطريق مرسوم على الخريطة، في التطبيق.",
 "وانت من مكتبك تشوف كلش، وما يدخل واحد بلا موافقتك.",
 "بلا مكالمات، بلا عناوين غالطة، بلا زبون يستنّى.",
 "زبائنك كاملهم، في جيب العامل.",
]

async def main():
    vm = await edge_tts.VoicesManager.create()
    dz = [v["ShortName"] for v in vm.voices
          if v["Locale"].startswith("ar-DZ") and v["Gender"] == "Male"]
    voice = dz[0] if dz else "ar-SA-HamedNeural"
    print("voice:", voice)
    for i, line in enumerate(LINES, 1):
        c = edge_tts.Communicate(line, voice, rate="+0%", pitch="-3Hz")
        await c.save("seg%d.mp3" % i)
        print("seg%d ok" % i, line[:28])

asyncio.run(main())
