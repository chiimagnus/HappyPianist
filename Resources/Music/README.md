# 乐曲资源

每首曲目一个目录，MusicXML、MXL、原谱 PDF、MIDI、录音与谱页均在同一曲目下，不再维护 SeedScoresArchive 等平行目录。

- [萨蒂《第一号吉姆诺佩蒂》](satie-gymnopedie-1/README.md)：CC0 来源、原谱与演奏编辑。`Resources/App/R1Recitals.bundle` 中的同版资源是明确的 App 部署归档，不是第二份制作源。
- 其余四首为用户提供的本地研究曲目，尚未核实原谱、编曲、录音及 PDF 的重新分发授权。按用户要求本地 Git LFS 版本化；不得据此认定具有公开发布许可。仅 Debug 构建选择这四份 MusicXML，保留原曲库相对路径和身份；MP3、MIDI、PDF 不进入 App。Release 仅包含已明确获许可的共同基准曲。

乐曲数据（MusicXML/MXL、MIDI、MP3、PDF、谱页）通过 Git LFS 管理，文档与来源 JSON 保留普通 Git；先执行 `git lfs pull`。源谱与辅助资料不被演奏音频引擎作为替代音源。
