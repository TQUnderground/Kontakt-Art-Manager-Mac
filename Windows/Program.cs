using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace KontaktArtManagerWin;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new MainForm());
    }
}

internal enum StatusFilter { All, LocalOnly, NewOnly, OkOnly }
internal enum OverlayScope { None, TileOnly, BannerOnly, Both }
internal enum ActiveViewMode { Workspace, About, Help }

internal sealed class LibraryEntry
{
    public string Name { get; set; } = "";
    public string Path { get; set; } = "";
    public string Vendor { get; set; } = "";
    public bool HasNIArtwork { get; set; }
    public string? LocalArtPath { get; set; }
    public bool IsChecked { get; set; }
    public bool IsBundleOnly { get; set; }
}

internal sealed record LogEntry(string Time, string Library, string Action, string Source, string Dest);

internal sealed class FinalizedOverlaySpec
{
    public bool HasOverlay { get; set; }
    public string Title { get; set; } = "";
    public string FontName { get; set; } = "Arial";
    public float BasePointSize { get; set; } = 34f;
    public bool IsBold { get; set; } = true;
    public bool IsItalic { get; set; }
}

public sealed class MainForm : Form
{
    private const string AppVersion = "v76";
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(10) };

    private readonly string _niRoot = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonDocuments),
        "NI Resources", "image");

    private readonly List<LibraryEntry> _libraries = new();
    private readonly List<int> _filteredIndices = new();
    private readonly List<LogEntry> _logs = new();

    private int _selectedMainIndex = -1;
    private int _maxScanDepth = 2;
    private bool _isSingleFolderMode;
    private string? _lastScannedRoot;
    private bool _isNightMode;
    private ActiveViewMode _viewMode = ActiveViewMode.Workspace;
    private StatusFilter _currentFilter = StatusFilter.All;
    private OverlayScope _activeScope = OverlayScope.TileOnly;

    private bool _isTileLocked;
    private bool _isBannerLocked;
    private float _tileZoom = 1.0f;
    private PointF _tilePan = PointF.Empty;
    private float _bannerZoom = 1.0f;
    private PointF _bannerPan = PointF.Empty;
    private bool _overlayBold = true;
    private bool _overlayItalic;

    private Bitmap? _cleanOriginal;
    private Bitmap? _finalizedTilePreview;
    private Bitmap? _finalizedBannerPreview;
    private FinalizedOverlaySpec _tileSpec = new();
    private FinalizedOverlaySpec _bannerSpec = new();
    private string _stagedSource = "None";
    private string _activeUrlString = "";

    private Point _tileDragStart;
    private bool _tileDragging;
    private Point _bannerDragStart;
    private bool _bannerDragging;

    // UI Controls
    private Panel _topBar = null!;
    private Panel _filterBar = null!;
    private Panel _workspacePanel = null!;
    private Panel _batchPanel = null!;
    private Panel _previewCard = null!;
    private Panel _overlayCard = null!;
    private Panel _historyBar = null!;
    private Panel _urlBar = null!;
    private Panel _helpBar = null!;
    private Panel _bottomBar = null!;
    private Panel _infoPanel = null!;
    private RichTextBox _infoBox = null!;

    private Button _selectFolderBtn = null!;
    private Button _depthMinusBtn = null!;
    private Label _depthLabel = null!;
    private Button _depthPlusBtn = null!;
    private Button _folderModeBtn = null!;
    private Button _themeBtn = null!;

    private ComboBox _filterCombo = null!;
    private Label _filterSummaryLabel = null!;

    private ListView _libraryList = null!;
    private Label _tickedLabel = null!;

    private Label _titleLabel = null!;
    private Label _metaLabel = null!;
    private TextBox _searchBox = null!;
    private TextBox _urlField = null!;

    private PictureBox _tileBox = null!;
    private PictureBox _bannerBox = null!;
    private Label _tileLockBadge = null!;
    private Label _bannerLockBadge = null!;
    private TrackBar _tileZoomBar = null!;
    private TrackBar _bannerZoomBar = null!;
    private Label _tileZoomPct = null!;
    private Label _bannerZoomPct = null!;
    private Button _lockTileBtn = null!;
    private Button _lockBannerBtn = null!;

    private Button _scopeTileBtn = null!;
    private Button _scopeBannerBtn = null!;
    private Button _scopeAllBtn = null!;
    private TextBox _overlayTextBox = null!;
    private ComboBox _fontSizeCombo = null!;
    private ComboBox _fontFamilyCombo = null!;
    private Button _boldBtn = null!;
    private Button _italicBtn = null!;

    private Label _helpLabel = null!;
    private Label _statusLabel = null!;

    public MainForm()
    {
        Text = $"Kontakt Art Manager ({AppVersion})";
        ClientSize = new Size(1380, 840);
        MinimumSize = new Size(1220, 760);
        StartPosition = FormStartPosition.CenterScreen;

        Directory.CreateDirectory(_niRoot);
        BuildLayout();
        ApplyTheme();
        UpdateFilterSummary();
    }

    private void BuildLayout()
    {
        _topBar = new Panel { Dock = DockStyle.Top, Height = 46, Padding = new Padding(8) };

        _selectFolderBtn = new Button { Text = "Select Libraries Folder...", Left = 10, Top = 8, Width = 185, Height = 30 };
        _selectFolderBtn.Click += (_, _) => SelectFolder();

        _depthMinusBtn = new Button { Text = "-", Left = 202, Top = 8, Width = 28, Height = 30 };
        _depthMinusBtn.Click += (_, _) => ChangeScanDepth(-1);

        _depthLabel = new Label { Text = "Scan Depth: 2", Left = 234, Top = 14, Width = 92, Height = 18, TextAlign = ContentAlignment.MiddleCenter };

        _depthPlusBtn = new Button { Text = "+", Left = 330, Top = 8, Width = 28, Height = 30 };
        _depthPlusBtn.Click += (_, _) => ChangeScanDepth(1);

        var scanAsLbl = new Label { Text = "Scan as:", Left = 368, Top = 14, Width = 54, Height = 18 };
        _folderModeBtn = new Button { Text = "Parent", Left = 424, Top = 8, Width = 120, Height = 30 };
        _folderModeBtn.Click += (_, _) => ToggleFolderMode();

        var csvBtn = new Button { Text = "Export Vendor CSV", Left = 552, Top = 8, Width = 145, Height = 30 };
        csvBtn.Click += (_, _) => ExportVendorCsv();

        _themeBtn = new Button { Text = "Night Mode", Left = 1250, Top = 8, Width = 115, Height = 30, Anchor = AnchorStyles.Top | AnchorStyles.Right };
        _themeBtn.Click += (_, _) => ToggleTheme();

        _topBar.Controls.AddRange(new Control[]
        {
            _selectFolderBtn, _depthMinusBtn, _depthLabel, _depthPlusBtn,
            scanAsLbl, _folderModeBtn, csvBtn, _themeBtn
        });

        _filterBar = new Panel { Dock = DockStyle.Top, Height = 40, Padding = new Padding(8) };
        var filterLbl = new Label { Text = "Filter List:", Left = 10, Top = 11, Width = 68, Height = 18 };

        _filterCombo = new ComboBox { Left = 80, Top = 8, Width = 175, DropDownStyle = ComboBoxStyle.DropDownList };
        _filterCombo.Items.AddRange(new object[] { "All (0)", "Local (0)", "New (0)", "OK (0)" });
        _filterCombo.SelectedIndex = 0;
        _filterCombo.SelectedIndexChanged += (_, _) =>
        {
            _currentFilter = (StatusFilter)_filterCombo.SelectedIndex;
            RebuildFilteredList(preserveSelection: true);
        };

        _filterSummaryLabel = new Label
        {
            Text = "[Local]: image in folder | [New]: needs art | [OK]: installed in NI Resources",
            Left = 266,
            Top = 11,
            Width = 1090,
            Height = 18,
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right
        };
        _filterBar.Controls.AddRange(new Control[] { filterLbl, _filterCombo, _filterSummaryLabel });

        _bottomBar = new Panel { Dock = DockStyle.Bottom, Height = 30 };
        _statusLabel = new Label
        {
            Text = "Ready. Select a libraries folder to begin.",
            Left = 12,
            Top = 6,
            Width = 980,
            Height = 18,
            Anchor = AnchorStyles.Left | AnchorStyles.Right
        };
        var aboutBtn = new Button { Text = "About", Left = 1004, Top = 3, Width = 72, Height = 24, Anchor = AnchorStyles.Right };
        aboutBtn.Click += (_, _) => SwitchView(ActiveViewMode.About);

        var helpBtn = new Button { Text = "Help", Left = 1082, Top = 3, Width = 68, Height = 24, Anchor = AnchorStyles.Right };
        helpBtn.Click += (_, _) => SwitchView(ActiveViewMode.Help);

        var copyLbl = new Label
        {
            Text = $"Copyright 2026 | {AppVersion}",
            Left = 1156,
            Top = 6,
            Width = 210,
            Height = 18,
            TextAlign = ContentAlignment.MiddleRight,
            Anchor = AnchorStyles.Right
        };
        _bottomBar.Controls.AddRange(new Control[] { _statusLabel, aboutBtn, helpBtn, copyLbl });

        _helpBar = new Panel { Dock = DockStyle.Bottom, Height = 28 };
        _helpLabel = new Label
        {
            Text = "Help: Choose a library folder, stage an image (Browse/Drop/URL), optionally burn text, and save Tile, Banner, or Both.",
            Left = 12,
            Top = 5,
            Width = 1350,
            Height = 18,
            Anchor = AnchorStyles.Left | AnchorStyles.Right
        };
        _helpBar.Controls.Add(_helpLabel);

        _workspacePanel = new Panel { Dock = DockStyle.Fill };

        // Left list + Batch panel
        var leftCol = new Panel { Left = 12, Top = 8, Width = 420, Height = 682, Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left };

        _libraryList = new ListView
        {
            Left = 0,
            Top = 0,
            Width = 420,
            Height = 542,
            View = View.Details,
            FullRowSelect = true,
            CheckBoxes = true,
            Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right
        };
        _libraryList.Columns.Add("Library", 345);
        _libraryList.Columns.Add("Status", 55);
        _libraryList.SelectedIndexChanged += (_, _) => OnListSelectionChanged();
        _libraryList.ItemChecked += (_, e) =>
        {
            if (e.Item.Tag is int mainIdx && _libraries.IndexInRange(mainIdx))
            {
                _libraries[mainIdx].IsChecked = e.Item.Checked;
                UpdateTickedCount();
            }
        };

        _batchPanel = new Panel { Left = 0, Top = 550, Width = 420, Height = 132, Anchor = AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right };
        var batchTitle = new Label { Text = "Batch Processing (Ticked Libraries):", Left = 8, Top = 6, Width = 260, Height = 18 };
        _tickedLabel = new Label { Text = "0 Ticked", Left = 310, Top = 6, Width = 100, Height = 18, TextAlign = ContentAlignment.MiddleRight };

        var tickShownBtn = new Button { Text = "Tick Shown", Left = 8, Top = 28, Width = 100, Height = 24 };
        tickShownBtn.Click += (_, _) => SetVisibleTicks(true);

        var clearTicksBtn = new Button { Text = "Clear Ticks", Left = 112, Top = 28, Width = 100, Height = 24 };
        clearTicksBtn.Click += (_, _) => ClearAllTicks();

        var tickLocalBtn = new Button { Text = "Tick Local", Left = 216, Top = 28, Width = 100, Height = 24 };
        tickLocalBtn.Click += (_, _) => TickLocalLibraries();

        var useExistingBtn = new Button { Text = "Use Existing Art", Left = 8, Top = 58, Width = 404, Height = 28 };
        useExistingBtn.Click += (_, _) => ApplyExistingLocalToTicked();

        var applyStagedBtn = new Button { Text = "Apply Search Result to All", Left = 8, Top = 92, Width = 404, Height = 28 };
        applyStagedBtn.Click += (_, _) => ApplyStagedToTicked();

        _batchPanel.Controls.AddRange(new Control[]
        {
            batchTitle, _tickedLabel, tickShownBtn, clearTicksBtn, tickLocalBtn, useExistingBtn, applyStagedBtn
        });

        leftCol.Controls.Add(_libraryList);
        leftCol.Controls.Add(_batchPanel);

        // Right workspace area
        int rx = 444;
        _titleLabel = new Label { Text = "Select a Kontakt Libraries Folder", Left = rx, Top = 8, Width = 920, Height = 26, Font = new Font("Segoe UI", 15f, FontStyle.Bold) };
        _metaLabel = new Label { Text = "", Left = rx, Top = 36, Width = 920, Height = 18 };

        _searchBox = new TextBox { Left = rx, Top = 60, Width = 340, Height = 26, PlaceholderText = "Search label / URL to load image..." };
        var loadUrlBtn = new Button { Text = "Load From URL", Left = rx + 348, Top = 59, Width = 125, Height = 28 };
        loadUrlBtn.Click += async (_, _) => await LoadImageFromUrlAsync(_searchBox.Text.Trim());

        var chooseFileBtn = new Button { Text = "Choose Image...", Left = rx + 480, Top = 59, Width = 135, Height = 28 };
        chooseFileBtn.Click += (_, _) => ChooseImageFile();

        var browserBtn = new Button { Text = "Browser Search", Left = rx + 622, Top = 59, Width = 125, Height = 28 };
        browserBtn.Click += (_, _) => OpenBrowserSearch();

        // Preview card (Tile 500x260 + Banner 1280x152)
        _previewCard = new Panel { Left = rx, Top = 96, Width = 530, Height = 490 };

        var tileLbl = new Label { Text = "Browser Tile (500 x 260) — Drag to Pan, Wheel to Zoom, or Drop File:", Left = 10, Top = 8, Width = 510, Height = 18 };
        _tileBox = new PictureBox
        {
            Left = 10,
            Top = 30,
            Width = 500,
            Height = 260,
            SizeMode = PictureBoxSizeMode.StretchImage,
            AllowDrop = true,
            BorderStyle = BorderStyle.FixedSingle
        };
        _tileBox.DragEnter += OnImageDragEnter;
        _tileBox.DragDrop += OnImageDragDrop;
        _tileBox.MouseDown += (_, e) => { if (e.Button == MouseButtons.Left && !_isTileLocked) { _tileDragging = true; _tileDragStart = e.Location; } };
        _tileBox.MouseMove += (_, e) =>
        {
            if (_tileDragging && !_isTileLocked && _cleanOriginal != null)
            {
                _tilePan.X += e.X - _tileDragStart.X;
                _tilePan.Y += e.Y - _tileDragStart.Y;
                _tileDragStart = e.Location;
                RebuildPreviews();
            }
        };
        _tileBox.MouseUp += (_, _) => _tileDragging = false;
        _tileBox.MouseWheel += (_, e) =>
        {
            if (!_isTileLocked && _cleanOriginal != null)
            {
                AdjustTileZoom(e.Delta > 0 ? 0.1f : -0.1f);
            }
        };

        _tileLockBadge = new Label
        {
            Text = "LOCKED",
            Left = 434,
            Top = 36,
            Width = 68,
            Height = 20,
            BackColor = Color.FromArgb(190, 0, 0, 0),
            ForeColor = Color.White,
            TextAlign = ContentAlignment.MiddleCenter,
            Visible = false
        };

        var tZoomLbl = new Label { Text = "Tile Zoom:", Left = 10, Top = 298, Width = 66, Height = 20 };
        _tileZoomBar = new TrackBar { Left = 80, Top = 294, Width = 200, Height = 28, Minimum = 100, Maximum = 300, Value = 100, TickStyle = TickStyle.None };
        _tileZoomBar.Scroll += (_, _) => { _tileZoom = _tileZoomBar.Value / 100f; _tileZoomPct.Text = $"{_tileZoomBar.Value}%"; RebuildPreviews(); };
        _tileZoomPct = new Label { Text = "100%", Left = 284, Top = 298, Width = 45, Height = 20, TextAlign = ContentAlignment.MiddleRight };

        var resetTileBtn = new Button { Text = "Reset", Left = 334, Top = 295, Width = 62, Height = 24 };
        resetTileBtn.Click += (_, _) => ResetTileFraming();

        _lockTileBtn = new Button { Text = "Lock Tile", Left = 402, Top = 295, Width = 108, Height = 24 };
        _lockTileBtn.Click += (_, _) => ToggleLockTile();

        var bannerLbl = new Label { Text = "NKS2 Hardware Banner (1280 x 152) — Drag to Pan or Drop File:", Left = 10, Top = 328, Width = 510, Height = 18 };
        _bannerBox = new PictureBox
        {
            Left = 10,
            Top = 350,
            Width = 500,
            Height = 60,
            SizeMode = PictureBoxSizeMode.StretchImage,
            AllowDrop = true,
            BorderStyle = BorderStyle.FixedSingle
        };
        _bannerBox.DragEnter += OnImageDragEnter;
        _bannerBox.DragDrop += OnImageDragDrop;
        _bannerBox.MouseDown += (_, e) => { if (e.Button == MouseButtons.Left && !_isBannerLocked) { _bannerDragging = true; _bannerDragStart = e.Location; } };
        _bannerBox.MouseMove += (_, e) =>
        {
            if (_bannerDragging && !_isBannerLocked && _cleanOriginal != null)
            {
                _bannerPan.X += e.X - _bannerDragStart.X;
                _bannerPan.Y += e.Y - _bannerDragStart.Y;
                _bannerDragStart = e.Location;
                RebuildPreviews();
            }
        };
        _bannerBox.MouseUp += (_, _) => _bannerDragging = false;

        _bannerLockBadge = new Label
        {
            Text = "LOCKED",
            Left = 434,
            Top = 354,
            Width = 68,
            Height = 18,
            BackColor = Color.FromArgb(190, 0, 0, 0),
            ForeColor = Color.White,
            TextAlign = ContentAlignment.MiddleCenter,
            Visible = false
        };

        var bZoomLbl = new Label { Text = "Banner Zoom:", Left = 10, Top = 418, Width = 80, Height = 20 };
        _bannerZoomBar = new TrackBar { Left = 92, Top = 414, Width = 188, Height = 28, Minimum = 100, Maximum = 300, Value = 100, TickStyle = TickStyle.None };
        _bannerZoomBar.Scroll += (_, _) => { _bannerZoom = _bannerZoomBar.Value / 100f; _bannerZoomPct.Text = $"{_bannerZoomBar.Value}%"; RebuildPreviews(); };
        _bannerZoomPct = new Label { Text = "100%", Left = 284, Top = 418, Width = 45, Height = 20, TextAlign = ContentAlignment.MiddleRight };

        var resetBannerBtn = new Button { Text = "Reset", Left = 334, Top = 415, Width = 62, Height = 24 };
        resetBannerBtn.Click += (_, _) => ResetBannerFraming();

        _lockBannerBtn = new Button { Text = "Lock Banner", Left = 402, Top = 415, Width = 108, Height = 24 };
        _lockBannerBtn.Click += (_, _) => ToggleLockBanner();

        _previewCard.Controls.AddRange(new Control[]
        {
            tileLbl, _tileLockBadge, _tileBox, tZoomLbl, _tileZoomBar, _tileZoomPct, resetTileBtn, _lockTileBtn,
            bannerLbl, _bannerLockBadge, _bannerBox, bZoomLbl, _bannerZoomBar, _bannerZoomPct, resetBannerBtn, _lockBannerBtn
        });

        // Overlay card + Save buttons on the right
        _overlayCard = new Panel { Left = rx + 540, Top = 96, Width = 380, Height = 245 };
        var ovTitle = new Label { Text = "Add Library Title to Picture", Left = 12, Top = 10, Width = 350, Height = 20, Font = new Font("Segoe UI", 10f, FontStyle.Bold) };

        var applyLbl = new Label { Text = "Apply to:", Left = 12, Top = 38, Width = 68, Height = 20 };
        _scopeTileBtn = new Button { Text = "Tile", Left = 84, Top = 35, Width = 88, Height = 26 };
        _scopeTileBtn.Click += (_, _) => SetScope(OverlayScope.TileOnly);
        _scopeBannerBtn = new Button { Text = "Banner", Left = 178, Top = 35, Width = 88, Height = 26 };
        _scopeBannerBtn.Click += (_, _) => SetScope(OverlayScope.BannerOnly);
        _scopeAllBtn = new Button { Text = "All", Left = 272, Top = 35, Width = 92, Height = 26 };
        _scopeAllBtn.Click += (_, _) => SetScope(OverlayScope.Both);

        _overlayTextBox = new TextBox { Left = 12, Top = 70, Width = 352, Height = 26, PlaceholderText = "Optional print text (click Burn Text to Pic)..." };
        _overlayTextBox.TextChanged += (_, _) => UpdateDraftPreview();

        _fontSizeCombo = new ComboBox { Left = 12, Top = 104, Width = 115, DropDownStyle = ComboBoxStyle.DropDownList };
        foreach (int sz in new[] { 34, 40, 48, 56, 64, 72, 84, 96 }) _fontSizeCombo.Items.Add($"Size: {sz} pt");
        _fontSizeCombo.SelectedIndex = 0;
        _fontSizeCombo.SelectedIndexChanged += (_, _) => UpdateDraftPreview();

        _fontFamilyCombo = new ComboBox { Left = 133, Top = 104, Width = 231, DropDownStyle = ComboBoxStyle.DropDownList };
        foreach (string f in BuildSortedFonts()) _fontFamilyCombo.Items.Add(f);
        _fontFamilyCombo.SelectedIndex = 0;
        _fontFamilyCombo.SelectedIndexChanged += (_, _) => UpdateDraftPreview();

        _boldBtn = new Button { Text = "Bold (ON)", Left = 12, Top = 138, Width = 170, Height = 26 };
        _boldBtn.Click += (_, _) => { _overlayBold = !_overlayBold; _boldBtn.Text = _overlayBold ? "Bold (ON)" : "Bold (OFF)"; UpdateDraftPreview(); };

        _italicBtn = new Button { Text = "Italic (OFF)", Left = 192, Top = 138, Width = 172, Height = 26 };
        _italicBtn.Click += (_, _) => { _overlayItalic = !_overlayItalic; _italicBtn.Text = _overlayItalic ? "Italic (ON)" : "Italic (OFF)"; UpdateDraftPreview(); };

        var revertBtn = new Button { Text = "Revert to Original", Left = 12, Top = 184, Width = 170, Height = 32 };
        revertBtn.Click += (_, _) => RevertOverlay();

        var burnBtn = new Button { Text = "Burn Text to Pic", Left = 190, Top = 184, Width = 174, Height = 32, BackColor = Color.FromArgb(52, 120, 210), ForeColor = Color.White, FlatStyle = FlatStyle.Flat };
        burnBtn.Click += (_, _) => BurnOverlay();

        _overlayCard.Controls.AddRange(new Control[]
        {
            ovTitle, applyLbl, _scopeTileBtn, _scopeBannerBtn, _scopeAllBtn,
            _overlayTextBox, _fontSizeCombo, _fontFamilyCombo, _boldBtn, _italicBtn, revertBtn, burnBtn
        });

        var saveTileBtn = new Button { Text = "Save Tile Only", Left = rx + 540, Top = 352, Width = 380, Height = 36, BackColor = Color.FromArgb(24, 92, 190), ForeColor = Color.White, FlatStyle = FlatStyle.Flat };
        saveTileBtn.Click += (_, _) => SaveCurrent(true, false, "Saved Tile Only");

        var saveBannerBtn = new Button { Text = "Save Banner Only", Left = rx + 540, Top = 396, Width = 380, Height = 36, BackColor = Color.FromArgb(28, 150, 72), ForeColor = Color.White, FlatStyle = FlatStyle.Flat };
        saveBannerBtn.Click += (_, _) => SaveCurrent(false, true, "Saved Banner Only");

        var saveBothBtn = new Button { Text = "Save Both to Library", Left = rx + 540, Top = 440, Width = 380, Height = 38, BackColor = Color.FromArgb(198, 36, 40), ForeColor = Color.White, FlatStyle = FlatStyle.Flat };
        saveBothBtn.Click += (_, _) => SaveCurrent(true, true, "Saved Both");

        _historyBar = new Panel { Left = rx, Top = 594, Width = 920, Height = 42 };
        var restoreBtn = new Button { Text = "Restore Backup", Left = 8, Top = 6, Width = 145, Height = 30 };
        restoreBtn.Click += (_, _) => RestoreBackup();

        var logBtn = new Button { Text = "Altered Log", Left = 160, Top = 6, Width = 125, Height = 30 };
        logBtn.Click += (_, _) => ShowAlteredLog();
        _historyBar.Controls.AddRange(new Control[] { restoreBtn, logBtn });

        _urlBar = new Panel { Left = rx, Top = 644, Width = 920, Height = 36 };
        var urlLbl = new Label { Text = "URL:", Left = 8, Top = 9, Width = 36, Height = 18 };
        _urlField = new TextBox { Left = 46, Top = 6, Width = 766, Height = 24, ReadOnly = true };
        var copyUrlBtn = new Button { Text = "Copy URL", Left = 820, Top = 5, Width = 92, Height = 26 };
        copyUrlBtn.Click += (_, _) =>
        {
            if (!string.IsNullOrWhiteSpace(_urlField.Text))
            {
                Clipboard.SetText(_urlField.Text);
                _statusLabel.Text = "Copied URL to clipboard.";
            }
        };
        _urlBar.Controls.AddRange(new Control[] { urlLbl, _urlField, copyUrlBtn });

        _workspacePanel.Controls.AddRange(new Control[]
        {
            leftCol, _titleLabel, _metaLabel, _searchBox, loadUrlBtn, chooseFileBtn, browserBtn,
            _previewCard, _overlayCard, saveTileBtn, saveBannerBtn, saveBothBtn, _historyBar, _urlBar
        });

        _infoPanel = new Panel { Dock = DockStyle.Fill, Visible = false, Padding = new Padding(14) };
        var backBtn = new Button { Text = "Back to Work View", Left = 14, Top = 12, Width = 160, Height = 32 };
        backBtn.Click += (_, _) => SwitchView(ActiveViewMode.Workspace);

        _infoBox = new RichTextBox { Left = 14, Top = 52, Width = 1330, Height = 640, ReadOnly = true, Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right };
        _infoPanel.Controls.AddRange(new Control[] { backBtn, _infoBox });

        Controls.Add(_infoPanel);
        Controls.Add(_workspacePanel);
        Controls.Add(_helpBar);
        Controls.Add(_bottomBar);
        Controls.Add(_filterBar);
        Controls.Add(_topBar);
    }

    private static List<string> BuildSortedFonts()
    {
        using var installed = new InstalledFontCollection();
        var names = installed.Families
            .Select(f => f.Name)
            .Where(n => !string.IsNullOrWhiteSpace(n))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
        names.Add("Pixel (Retro)");
        names.Sort(StringComparer.OrdinalIgnoreCase);
        return names;
    }

    private void SwitchView(ActiveViewMode mode)
    {
        _viewMode = mode;
        _workspacePanel.Visible = mode == ActiveViewMode.Workspace;
        _infoPanel.Visible = mode != ActiveViewMode.Workspace;

        if (mode == ActiveViewMode.About)
        {
            _infoBox.Text =
                $"Kontakt Art Manager ({AppVersion}) — Windows Port\n\n" +
                $"• Output folder: {_niRoot}\n" +
                "• Creates timestamped snapshots under _backups before overwriting existing assets.\n" +
                "• Use at your own risk and verify results in Kontakt / Komplete Kontrol.";
        }
        else if (mode == ActiveViewMode.Help)
        {
            _infoBox.Text =
                "Quick Start\n" +
                "1. Click 'Select Libraries Folder...' and choose a parent folder (or toggle 'Scan as: Single Library').\n" +
                "2. Select a library, then load an image via 'Choose Image...', 'Load From URL', or drag-and-drop onto Tile/Banner.\n" +
                "3. Optionally enter text, pick Tile/Banner/All, click 'Burn Text to Pic', and save Tile, Banner, or Both.";
        }
    }

    private void ToggleTheme()
    {
        _isNightMode = !_isNightMode;
        _themeBtn.Text = _isNightMode ? "Day Mode" : "Night Mode";
        ApplyTheme();
    }

    private void ApplyTheme()
    {
        var bg = _isNightMode ? Color.FromArgb(28, 31, 38) : Color.FromArgb(228, 232, 238);
        var panel = _isNightMode ? Color.FromArgb(39, 44, 54) : Color.FromArgb(242, 245, 249);
        var fg = _isNightMode ? Color.FromArgb(238, 241, 245) : Color.FromArgb(24, 28, 34);

        BackColor = bg;
        ForeColor = fg;
        foreach (var p in new[] { _topBar, _filterBar, _workspacePanel, _batchPanel, _previewCard, _overlayCard, _historyBar, _urlBar, _helpBar, _bottomBar, _infoPanel })
        {
            p.BackColor = panel;
            p.ForeColor = fg;
        }
        _tileBox.BackColor = _isNightMode ? Color.FromArgb(22, 25, 30) : Color.FromArgb(214, 218, 224);
        _bannerBox.BackColor = _isNightMode ? Color.FromArgb(22, 25, 30) : Color.FromArgb(214, 218, 224);
    }

    private void ChangeScanDepth(int delta)
    {
        int next = Math.Clamp(_maxScanDepth + delta, 1, 10);
        if (next == _maxScanDepth) return;
        _maxScanDepth = next;
        _depthLabel.Text = $"Scan Depth: {_maxScanDepth}";
        if (!_isSingleFolderMode && !string.IsNullOrWhiteSpace(_lastScannedRoot) && Directory.Exists(_lastScannedRoot))
        {
            ScanLibraries(_lastScannedRoot);
        }
    }

    private void ToggleFolderMode()
    {
        _isSingleFolderMode = !_isSingleFolderMode;
        _folderModeBtn.Text = _isSingleFolderMode ? "Single Library" : "Parent";
        if (!string.IsNullOrWhiteSpace(_lastScannedRoot) && Directory.Exists(_lastScannedRoot))
        {
            if (_isSingleFolderMode) LoadSingleFolder(_lastScannedRoot);
            else ScanLibraries(_lastScannedRoot);
        }
    }

    private void SelectFolder()
    {
        using var dlg = new FolderBrowserDialog();
        if (dlg.ShowDialog(this) != DialogResult.OK) return;
        _lastScannedRoot = dlg.SelectedPath;
        if (_isSingleFolderMode) LoadSingleFolder(dlg.SelectedPath);
        else ScanLibraries(dlg.SelectedPath);
    }

    private void LoadSingleFolder(string folderPath)
    {
        string std = Path.GetFullPath(folderPath);
        string name = Path.GetFileName(std);
        _libraries.Clear();
        _libraries.Add(new LibraryEntry
        {
            Name = name,
            Path = std,
            Vendor = "Standalone / Root",
            HasNIArtwork = HasNIArtwork(name),
            LocalArtPath = FindLocalImage(std),
            IsBundleOnly = false
        });
        RebuildFilteredList(preserveSelection: false);
        _statusLabel.Text = $"Loaded single folder '{name}'.";
    }

    private void ScanLibraries(string rootPath)
    {
        string stdRoot = Path.GetFullPath(rootPath);
        int rootParts = stdRoot.Split(Path.DirectorySeparatorChar, StringSplitOptions.RemoveEmptyEntries).Length;
        var skipDirs = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            { "samples", "sample", "audio", "ir", "impulses", "_backups", "documentation", "manuals" };
        var found = new Dictionary<string, LibraryEntry>(StringComparer.OrdinalIgnoreCase);

        foreach (string file in EnumerateFilesBounded(stdRoot, rootParts, _maxScanDepth, skipDirs))
        {
            string ext = Path.GetExtension(file).ToLowerInvariant();
            bool isInstrument = ext is ".nki" or ".nkm" or ".nkb";
            bool isBundle = ext is ".nkr" or ".nkc";
            if (!isInstrument && !isBundle) continue;

            string? libDir = ResolveLibraryDir(file, stdRoot, rootParts, _maxScanDepth);
            if (string.IsNullOrWhiteSpace(libDir)) continue;

            if (found.TryGetValue(libDir, out var existing) && !existing.IsBundleOnly)
                continue;

            string name = Path.GetFileName(libDir);
            string? parent = Directory.GetParent(libDir)?.FullName;
            string vendor = (!string.IsNullOrEmpty(parent) && !string.Equals(parent, stdRoot, StringComparison.OrdinalIgnoreCase))
                ? Path.GetFileName(parent)
                : "Standalone / Root";

            found[libDir] = new LibraryEntry
            {
                Name = name,
                Path = libDir,
                Vendor = vendor,
                HasNIArtwork = HasNIArtwork(name),
                LocalArtPath = FindLocalImage(libDir),
                IsBundleOnly = isBundle && !isInstrument
            };
        }

        _libraries.Clear();
        _libraries.AddRange(found.Values.OrderBy(x => x.Name, StringComparer.OrdinalIgnoreCase));
        RebuildFilteredList(preserveSelection: false);
        _statusLabel.Text = $"Found {_libraries.Count} libraries (Scan Depth: {_maxScanDepth}).";
    }

    private static IEnumerable<string> EnumerateFilesBounded(string dir, int rootParts, int maxDepth, HashSet<string> skipDirs)
    {
        var stack = new Stack<string>();
        stack.Push(dir);

        while (stack.Count > 0)
        {
            string current = stack.Pop();
            int depth = current.Split(Path.DirectorySeparatorChar, StringSplitOptions.RemoveEmptyEntries).Length - rootParts;
            if (depth > maxDepth) continue;

            string[] files = Array.Empty<string>();
            try { files = Directory.GetFiles(current); } catch { }
            foreach (string f in files) yield return f;

            if (depth < maxDepth)
            {
                string[] subDirs = Array.Empty<string>();
                try { subDirs = Directory.GetDirectories(current); } catch { }
                foreach (string sd in subDirs)
                {
                    if (!skipDirs.Contains(Path.GetFileName(sd)))
                        stack.Push(sd);
                }
            }
        }
    }

    private static string? ResolveLibraryDir(string filePath, string rootPath, int rootParts, int depthLimit)
    {
        var commonSub = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            { "instruments", "nki", "nkm", "nkb", "multis", "banks", "presets", "patches", "snapshots", "articulations", "maps", "zones", "documentation", "manuals", "misc" };

        string? cur = Path.GetDirectoryName(filePath);
        while (!string.IsNullOrEmpty(cur) && !string.Equals(cur, rootPath, StringComparison.OrdinalIgnoreCase)
               && commonSub.Contains(Path.GetFileName(cur)))
        {
            cur = Path.GetDirectoryName(cur);
        }

        if (string.IsNullOrEmpty(cur) || string.Equals(cur, rootPath, StringComparison.OrdinalIgnoreCase))
            return null;

        var parts = cur.Split(Path.DirectorySeparatorChar, StringSplitOptions.RemoveEmptyEntries).ToList();
        int maxParts = rootParts + Math.Max(1, depthLimit);
        if (parts.Count > maxParts)
        {
            parts = parts.Take(maxParts).ToList();
            cur = (Path.DirectorySeparatorChar == '/' ? "/" : "") + string.Join(Path.DirectorySeparatorChar.ToString(), parts);
        }

        return string.Equals(cur, rootPath, StringComparison.OrdinalIgnoreCase) ? null : cur;
    }

    private bool HasNIArtwork(string libName)
    {
        string dir = Path.Combine(_niRoot, libName);
        return File.Exists(Path.Combine(dir, "MST_artwork.png")) || File.Exists(Path.Combine(dir, "NKS2_hardware_banner.png"));
    }

    private static string? FindLocalImage(string folder)
    {
        var exts = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { ".png", ".jpg", ".jpeg", ".webp" };
        string[] keys = { "mst_artwork", "wallpaper", "artwork", "cover", "banner", "logo" };
        try
        {
            return Directory.GetFiles(folder)
                .Where(f => exts.Contains(Path.GetExtension(f)))
                .Select(f =>
                {
                    string low = Path.GetFileNameWithoutExtension(f).ToLowerInvariant();
                    int score = 1;
                    for (int i = 0; i < keys.Length; i++)
                        if (low.Contains(keys[i])) score += 10 - i;
                    return (score, f);
                })
                .OrderByDescending(x => x.score)
                .Select(x => x.f)
                .FirstOrDefault();
        }
        catch { return null; }
    }

    private void RebuildFilteredList(bool preserveSelection)
    {
        int prevMain = _selectedMainIndex;
        _filteredIndices.Clear();

        for (int i = 0; i < _libraries.Count; i++)
        {
            var l = _libraries[i];
            bool match = _currentFilter switch
            {
                StatusFilter.LocalOnly => !l.HasNIArtwork && l.LocalArtPath != null,
                StatusFilter.NewOnly => !l.HasNIArtwork && l.LocalArtPath == null,
                StatusFilter.OkOnly => l.HasNIArtwork,
                _ => true
            };
            if (match) _filteredIndices.Add(i);
        }

        int localCount = _libraries.Count(l => !l.HasNIArtwork && l.LocalArtPath != null);
        int newCount = _libraries.Count(l => !l.HasNIArtwork && l.LocalArtPath == null);
        int okCount = _libraries.Count(l => l.HasNIArtwork);

        _filterCombo.Items[0] = $"All ({_libraries.Count})";
        _filterCombo.Items[1] = $"Local ({localCount})";
        _filterCombo.Items[2] = $"New ({newCount})";
        _filterCombo.Items[3] = $"OK ({okCount})";
        _filterCombo.SelectedIndex = (int)_currentFilter;

        _libraryList.BeginUpdate();
        _libraryList.Items.Clear();
        foreach (int mainIdx in _filteredIndices)
        {
            var l = _libraries[mainIdx];
            string status = l.HasNIArtwork ? "[OK]" : (l.LocalArtPath != null ? "[Local]" : "[New]");
            string label = $"{l.Name}{(l.IsBundleOnly ? "*" : "")}";
            var item = new ListViewItem(new[] { label, status }) { Checked = l.IsChecked, Tag = mainIdx };
            _libraryList.Items.Add(item);
        }
        _libraryList.EndUpdate();
        UpdateTickedCount();

        if (preserveSelection && prevMain >= 0 && _filteredIndices.Contains(prevMain))
        {
            int row = _filteredIndices.IndexOf(prevMain);
            _libraryList.Items[row].Selected = true;
            SelectMainIndex(prevMain);
        }
        else if (_filteredIndices.Count > 0)
        {
            _libraryList.Items[0].Selected = true;
            SelectMainIndex(_filteredIndices[0]);
        }
        else
        {
            _selectedMainIndex = -1;
            _titleLabel.Text = "No Libraries Match Filter";
            _metaLabel.Text = "";
            ClearImages();
        }
    }

    private void OnListSelectionChanged()
    {
        if (_libraryList.SelectedIndices.Count > 0)
        {
            int row = _libraryList.SelectedIndices[0];
            if (_filteredIndices.IndexInRange(row))
                SelectMainIndex(_filteredIndices[row]);
        }
    }

    private void SelectMainIndex(int mainIdx)
    {
        if (!_libraries.IndexInRange(mainIdx)) return;
        _selectedMainIndex = mainIdx;
        var lib = _libraries[mainIdx];

        _titleLabel.Text = $"{lib.Name}{(lib.IsBundleOnly ? "* (* bundle folder)" : "")}";
        _metaLabel.Text = $"Vendor Folder: {lib.Vendor} | {lib.Path}";
        _overlayTextBox.Text = "";
        _overlayTextBox.PlaceholderText = $"Optional print text (e.g. {lib.Name})...";
        _searchBox.Text = $"{(lib.Vendor != "Standalone / Root" ? lib.Vendor + " " : "")}{lib.Name} Kontakt";

        string outDir = Path.Combine(_niRoot, lib.Name);
        string artPng = Path.Combine(outDir, "MST_artwork.png");
        string bannerPng = Path.Combine(outDir, "NKS2_hardware_banner.png");

        if (File.Exists(artPng))
        {
            var img = LoadBitmapNoLock(artPng);
            if (img != null) { StageImage(img, "Existing NI Artwork", artPng); return; }
        }
        if (File.Exists(bannerPng))
        {
            var img = LoadBitmapNoLock(bannerPng);
            if (img != null) { StageImage(img, "Existing NI Banner", bannerPng); return; }
        }
        if (!string.IsNullOrEmpty(lib.LocalArtPath) && File.Exists(lib.LocalArtPath))
        {
            var img = LoadBitmapNoLock(lib.LocalArtPath);
            if (img != null) { StageImage(img, $"Local: {Path.GetFileName(lib.LocalArtPath)}", lib.LocalArtPath); return; }
        }

        ClearImages();
        _urlField.Text = artPng;
        _statusLabel.Text = $"No local artwork found for {lib.Name}. Load an image or drag onto preview.";
    }

    private static Bitmap? LoadBitmapNoLock(string filePath)
    {
        try
        {
            byte[] bytes = File.ReadAllBytes(filePath);
            using var ms = new MemoryStream(bytes);
            using var tmp = Image.FromStream(ms);
            return new Bitmap(tmp);
        }
        catch { return null; }
    }

    private void ClearImages()
    {
        _cleanOriginal?.Dispose(); _cleanOriginal = null;
        _finalizedTilePreview?.Dispose(); _finalizedTilePreview = null;
        _finalizedBannerPreview?.Dispose(); _finalizedBannerPreview = null;
        _tileSpec = new FinalizedOverlaySpec();
        _bannerSpec = new FinalizedOverlaySpec();
        _stagedSource = "None";
        _tileBox.Image = null;
        _bannerBox.Image = null;
    }

    private void StageImage(Bitmap img, string source, string urlOrPath)
    {
        _cleanOriginal?.Dispose();
        _cleanOriginal = new Bitmap(img);
        _stagedSource = source;
        _activeUrlString = urlOrPath;
        _urlField.Text = urlOrPath;

        if (!_isTileLocked) { _tileSpec = new FinalizedOverlaySpec(); _tileZoom = 1f; _tilePan = PointF.Empty; _tileZoomBar.Value = 100; _tileZoomPct.Text = "100%"; }
        if (!_isBannerLocked) { _bannerSpec = new FinalizedOverlaySpec(); _bannerZoom = 1f; _bannerPan = PointF.Empty; _bannerZoomBar.Value = 100; _bannerZoomPct.Text = "100%"; }

        RebuildPreviews();
        _statusLabel.Text = $"Staged {source}.";
    }

    private void ChooseImageFile()
    {
        using var ofd = new OpenFileDialog { Filter = "Images (*.png;*.jpg;*.jpeg;*.webp;*.bmp)|*.png;*.jpg;*.jpeg;*.webp;*.bmp|All Files (*.*)|*.*" };
        if (ofd.ShowDialog(this) == DialogResult.OK)
        {
            var bmp = LoadBitmapNoLock(ofd.FileName);
            if (bmp != null) StageImage(bmp, $"File: {Path.GetFileName(ofd.FileName)}", ofd.FileName);
        }
    }

    private async Task LoadImageFromUrlAsync(string input)
    {
        if (string.IsNullOrWhiteSpace(input)) return;
        if (!Uri.TryCreate(input, UriKind.Absolute, out var uri) || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            _statusLabel.Text = "Enter a valid http/https image URL or click Browser Search.";
            return;
        }
        try
        {
            byte[] bytes = await Http.GetByteArrayAsync(uri);
            using var ms = new MemoryStream(bytes);
            using var tmp = Image.FromStream(ms);
            StageImage(new Bitmap(tmp), "Web Image", uri.AbsoluteUri);
        }
        catch (Exception ex)
        {
            _statusLabel.Text = $"URL load failed: {ex.Message}";
        }
    }

    private void OpenBrowserSearch()
    {
        string q = _searchBox.Text.Trim();
        if (string.IsNullOrWhiteSpace(q)) return;
        string url = $"https://duckduckgo.com/?q={Uri.EscapeDataString(q)}&iax=images&ia=images";
        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(url) { UseShellExecute = true });
    }

    private void OnImageDragEnter(object? sender, DragEventArgs e)
    {
        if (e.Data != null && (e.Data.GetDataPresent(DataFormats.FileDrop) || e.Data.GetDataPresent(DataFormats.Text)))
            e.Effect = DragDropEffects.Copy;
    }

    private async void OnImageDragDrop(object? sender, DragEventArgs e)
    {
        if (e.Data == null) return;
        if (e.Data.GetDataPresent(DataFormats.FileDrop) && e.Data.GetData(DataFormats.FileDrop) is string[] files && files.Length > 0)
        {
            var bmp = LoadBitmapNoLock(files[0]);
            if (bmp != null) StageImage(bmp, $"Dropped: {Path.GetFileName(files[0])}", files[0]);
        }
        else if (e.Data.GetDataPresent(DataFormats.Text) && e.Data.GetData(DataFormats.Text) is string txt)
        {
            await LoadImageFromUrlAsync(txt.Trim());
        }
    }

    private void AdjustTileZoom(float delta)
    {
        _tileZoom = Math.Clamp(_tileZoom + delta, 1.0f, 3.0f);
        int pct = (int)Math.Round(_tileZoom * 100);
        _tileZoomBar.Value = pct;
        _tileZoomPct.Text = $"{pct}%";
        RebuildPreviews();
    }

    private void ResetTileFraming()
    {
        _tileZoom = 1.0f; _tilePan = PointF.Empty; _tileZoomBar.Value = 100; _tileZoomPct.Text = "100%";
        RebuildPreviews();
    }

    private void ResetBannerFraming()
    {
        _bannerZoom = 1.0f; _bannerPan = PointF.Empty; _bannerZoomBar.Value = 100; _bannerZoomPct.Text = "100%";
        RebuildPreviews();
    }

    private void ToggleLockTile()
    {
        _isTileLocked = !_isTileLocked;
        _lockTileBtn.Text = _isTileLocked ? "Unlock Tile" : "Lock Tile";
        _tileLockBadge.Visible = _isTileLocked;
    }

    private void ToggleLockBanner()
    {
        _isBannerLocked = !_isBannerLocked;
        _lockBannerBtn.Text = _isBannerLocked ? "Unlock Banner" : "Lock Banner";
        _bannerLockBadge.Visible = _isBannerLocked;
    }

    private void SetScope(OverlayScope scope)
    {
        _activeScope = scope;
        RebuildPreviews();
        UpdateDraftPreview();
    }

    private FinalizedOverlaySpec BuildDraftSpec()
    {
        string rawSize = _fontSizeCombo.SelectedItem?.ToString() ?? "Size: 34 pt";
        string digits = new string(rawSize.Where(char.IsDigit).ToArray());
        float size = float.TryParse(digits, out float s) ? Math.Max(34f, s) : 34f;
        string font = _fontFamilyCombo.SelectedItem?.ToString() ?? "Arial";
        string title = _overlayTextBox.Text.Trim();

        return new FinalizedOverlaySpec
        {
            HasOverlay = !string.IsNullOrWhiteSpace(title),
            Title = title,
            FontName = font,
            BasePointSize = size,
            IsBold = _overlayBold,
            IsItalic = _overlayItalic
        };
    }

    private void UpdateDraftPreview()
    {
        if (_cleanOriginal == null) return;
        var draft = BuildDraftSpec();
        if (!_isTileLocked && (_activeScope == OverlayScope.TileOnly || _activeScope == OverlayScope.Both))
            _tileBox.Image = RenderCanvas(_cleanOriginal, new Size(500, 260), _tileZoom, _tilePan, draft);
        if (!_isBannerLocked && (_activeScope == OverlayScope.BannerOnly || _activeScope == OverlayScope.Both))
            _bannerBox.Image = RenderCanvas(_cleanOriginal, new Size(1280, 152), _bannerZoom, _bannerPan, draft);
    }

    private void RevertOverlay()
    {
        if (_cleanOriginal == null) return;
        if (!_isTileLocked && (_activeScope == OverlayScope.TileOnly || _activeScope == OverlayScope.Both))
            _tileSpec = new FinalizedOverlaySpec();
        if (!_isBannerLocked && (_activeScope == OverlayScope.BannerOnly || _activeScope == OverlayScope.Both))
            _bannerSpec = new FinalizedOverlaySpec();
        RebuildPreviews();
    }

    private void BurnOverlay()
    {
        if (_cleanOriginal == null) return;
        var draft = BuildDraftSpec();
        if (!draft.HasOverlay) { _statusLabel.Text = "Enter title text first."; return; }

        if (!_isTileLocked && (_activeScope == OverlayScope.TileOnly || _activeScope == OverlayScope.Both))
            _tileSpec = CloneSpec(draft);
        if (!_isBannerLocked && (_activeScope == OverlayScope.BannerOnly || _activeScope == OverlayScope.Both))
            _bannerSpec = CloneSpec(draft);

        RebuildPreviews();
        _statusLabel.Text = $"Burned '{draft.Title}' into preview.";
    }

    private static FinalizedOverlaySpec CloneSpec(FinalizedOverlaySpec s) => new()
    {
        HasOverlay = s.HasOverlay,
        Title = s.Title,
        FontName = s.FontName,
        BasePointSize = s.BasePointSize,
        IsBold = s.IsBold,
        IsItalic = s.IsItalic
    };

    private void RebuildPreviews()
    {
        if (_cleanOriginal == null) return;
        if (!_isTileLocked)
        {
            _finalizedTilePreview?.Dispose();
            _finalizedTilePreview = RenderCanvas(_cleanOriginal, new Size(500, 260), _tileZoom, _tilePan, _tileSpec);
            _tileBox.Image = _finalizedTilePreview;
        }
        if (!_isBannerLocked)
        {
            _finalizedBannerPreview?.Dispose();
            _finalizedBannerPreview = RenderCanvas(_cleanOriginal, new Size(1280, 152), _bannerZoom, _bannerPan, _bannerSpec);
            _bannerBox.Image = _finalizedBannerPreview;
        }
    }

    private static Bitmap RenderCanvas(Bitmap src, Size target, float zoom, PointF pan, FinalizedOverlaySpec spec)
    {
        var bmp = new Bitmap(target.Width, target.Height, PixelFormat.Format32bppArgb);
        using var g = Graphics.FromImage(bmp);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.Clear(Color.FromArgb(30, 34, 42));

        float effZoom = Math.Max(1.0f, zoom);
        float baseScale = Math.Max((float)target.Width / src.Width, (float)target.Height / src.Height);
        float scale = baseScale * effZoom;
        float drawW = src.Width * scale;
        float drawH = src.Height * scale;
        float maxX = Math.Max(0f, (drawW - target.Width) / 2f);
        float maxY = Math.Max(0f, (drawH - target.Height) / 2f);
        float px = Math.Clamp(pan.X, -maxX, maxX);
        float py = Math.Clamp(pan.Y, -maxY, maxY);
        float dx = (target.Width - drawW) / 2f + px;
        float dy = (target.Height - drawH) / 2f + py;

        g.DrawImage(src, dx, dy, drawW, drawH);

        if (spec.HasOverlay && !string.IsNullOrWhiteSpace(spec.Title))
        {
            float factor = target.Width > target.Height * 4f ? target.Height * 0.36f : target.Height * 0.115f;
            float pt = Math.Max(12f, factor * Math.Max(1f, spec.BasePointSize / 34f));
            string family = spec.FontName == "Pixel (Retro)" ? "Consolas" : spec.FontName;

            FontStyle style = FontStyle.Regular;
            if (spec.IsBold) style |= FontStyle.Bold;
            if (spec.IsItalic) style |= FontStyle.Italic;

            Font font;
            try { font = new Font(family, pt, style, GraphicsUnit.Pixel); }
            catch { font = new Font("Arial", pt, style, GraphicsUnit.Pixel); }

            using (font)
            {
                var fmt = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                var rect = new RectangleF(target.Width * 0.05f, target.Height * 0.1f, target.Width * 0.9f, target.Height * 0.8f);
                using var shadow = new SolidBrush(Color.FromArgb(200, 0, 0, 0));
                using var fg = new SolidBrush(Color.White);
                var shadowRect = new RectangleF(rect.X + 2f, rect.Y + 2f, rect.Width, rect.Height);
                g.DrawString(spec.Title, font, shadow, shadowRect, fmt);
                g.DrawString(spec.Title, font, fg, rect, fmt);
            }
        }

        return bmp;
    }

    private void SaveCurrent(bool saveTile, bool saveBanner, string action)
    {
        if (!_libraries.IndexInRange(_selectedMainIndex) || _cleanOriginal == null)
        {
            _statusLabel.Text = "Select a library and stage an image first.";
            return;
        }
        var lib = _libraries[_selectedMainIndex];
        WriteAssets(lib.Name, _cleanOriginal, action, _stagedSource, saveTile, saveBanner,
            _tileSpec.HasOverlay ? _tileSpec : new FinalizedOverlaySpec(),
            _bannerSpec.HasOverlay ? _bannerSpec : new FinalizedOverlaySpec());
        lib.HasNIArtwork = HasNIArtwork(lib.Name);
        RebuildFilteredList(preserveSelection: true);
        _statusLabel.Text = $"{action} for '{lib.Name}'.";
    }

    private void WriteAssets(
        string libName, Bitmap baseImg, string action, string source,
        bool saveTile, bool saveBanner, FinalizedOverlaySpec tileSpec, FinalizedOverlaySpec bannerSpec)
    {
        string dir = Path.Combine(_niRoot, libName);
        Directory.CreateDirectory(dir);

        var targets = new List<string>();
        if (saveTile) { targets.Add("MST_artwork.png"); targets.Add("MST_plugin.png"); }
        if (saveBanner) targets.Add("NKS2_hardware_banner.png");

        var existing = targets.Where(f => File.Exists(Path.Combine(dir, f))).ToList();
        if (existing.Count > 0)
        {
            string stamp = DateTime.Now.ToString("yyyy-MM-dd_HH-mm-ss");
            string bDir = Path.Combine(dir, "_backups", stamp);
            Directory.CreateDirectory(bDir);
            foreach (string f in existing)
                File.Copy(Path.Combine(dir, f), Path.Combine(bDir, f), overwrite: true);
        }

        if (saveTile)
        {
            using var art = RenderCanvas(baseImg, new Size(500, 260), _tileZoom, _tilePan, tileSpec);
            art.Save(Path.Combine(dir, "MST_artwork.png"), ImageFormat.Png);

            var pluginPan = new PointF(_tilePan.X * (268f / 500f), _tilePan.Y * (132f / 260f));
            using var plugin = RenderCanvas(baseImg, new Size(268, 132), _tileZoom, pluginPan, tileSpec);
            plugin.Save(Path.Combine(dir, "MST_plugin.png"), ImageFormat.Png);
        }

        if (saveBanner)
        {
            using var banner = RenderCanvas(baseImg, new Size(1280, 152), _bannerZoom, _bannerPan, bannerSpec);
            banner.Save(Path.Combine(dir, "NKS2_hardware_banner.png"), ImageFormat.Png);
        }

        _logs.Insert(0, new LogEntry(DateTime.Now.ToString("HH:mm:ss"), libName, action, source, dir));
    }

    private void ApplyExistingLocalToTicked()
    {
        int count = 0;
        foreach (var l in _libraries.Where(x => x.IsChecked && !string.IsNullOrEmpty(x.LocalArtPath) && File.Exists(x.LocalArtPath)))
        {
            using var bmp = LoadBitmapNoLock(l.LocalArtPath!);
            if (bmp != null)
            {
                WriteAssets(l.Name, bmp, "Batch Existing Art", Path.GetFileName(l.LocalArtPath!), true, true, new FinalizedOverlaySpec(), new FinalizedOverlaySpec());
                l.HasNIArtwork = true;
                l.IsChecked = false;
                count++;
            }
        }
        RebuildFilteredList(preserveSelection: true);
        _statusLabel.Text = $"Applied existing folder artwork to {count} ticked libraries.";
    }

    private void ApplyStagedToTicked()
    {
        if (_cleanOriginal == null) { _statusLabel.Text = "Stage an image first."; return; }
        int count = 0;
        foreach (var l in _libraries.Where(x => x.IsChecked))
        {
            WriteAssets(l.Name, _cleanOriginal, "Batch Search/Preview", _stagedSource, true, true,
                _tileSpec.HasOverlay ? _tileSpec : new FinalizedOverlaySpec(),
                _bannerSpec.HasOverlay ? _bannerSpec : new FinalizedOverlaySpec());
            l.HasNIArtwork = true;
            l.IsChecked = false;
            count++;
        }
        RebuildFilteredList(preserveSelection: true);
        _statusLabel.Text = $"Applied staged artwork to {count} ticked libraries.";
    }

    private void RestoreBackup()
    {
        if (!_libraries.IndexInRange(_selectedMainIndex)) return;
        var lib = _libraries[_selectedMainIndex];
        string bRoot = Path.Combine(_niRoot, lib.Name, "_backups");
        if (!Directory.Exists(bRoot)) { _statusLabel.Text = $"No backup for {lib.Name}."; return; }

        string? latest = Directory.GetDirectories(bRoot).OrderBy(d => d).LastOrDefault();
        if (latest == null) { _statusLabel.Text = $"No backup snapshot for {lib.Name}."; return; }

        string destDir = Path.Combine(_niRoot, lib.Name);
        foreach (string f in Directory.GetFiles(latest))
            File.Copy(f, Path.Combine(destDir, Path.GetFileName(f)), overwrite: true);

        SelectMainIndex(_selectedMainIndex);
        _statusLabel.Text = $"Restored backup for {lib.Name}.";
    }

    private void ShowAlteredLog()
    {
        string text = _logs.Count == 0
            ? "No libraries altered in this session."
            : string.Join(Environment.NewLine, _logs.Select(x => $"{x.Time} | {x.Library} | {x.Action} ({x.Source})"));
        MessageBox.Show(this, text, $"Altered Libraries ({_logs.Count})");
    }

    private void ExportVendorCsv()
    {
        if (_libraries.Count == 0) return;
        using var sfd = new SaveFileDialog { Filter = "CSV Files (*.csv)|*.csv", FileName = "Kontakt_Libraries_Vendor_Guide.csv" };
        if (sfd.ShowDialog(this) != DialogResult.OK) return;

        var sb = new StringBuilder();
        sb.AppendLine("Library Folder,Detected Vendor Folder,Artwork Installed,Path");
        foreach (var l in _libraries)
            sb.AppendLine($""{l.Name}","{l.Vendor}","{(l.HasNIArtwork ? "Yes" : "No")}","{l.Path}"");

        File.WriteAllText(sfd.FileName, sb.ToString(), Encoding.UTF8);
        _statusLabel.Text = $"Exported CSV to {Path.GetFileName(sfd.FileName)}.";
    }

    private void SetVisibleTicks(bool value)
    {
        foreach (ListViewItem item in _libraryList.Items)
        {
            item.Checked = value;
            if (item.Tag is int idx && _libraries.IndexInRange(idx))
                _libraries[idx].IsChecked = value;
        }
        UpdateTickedCount();
    }

    private void ClearAllTicks()
    {
        foreach (var l in _libraries) l.IsChecked = false;
        foreach (ListViewItem item in _libraryList.Items) item.Checked = false;
        UpdateTickedCount();
    }

    private void TickLocalLibraries()
    {
        foreach (ListViewItem item in _libraryList.Items)
        {
            if (item.Tag is int idx && _libraries.IndexInRange(idx))
            {
                bool tick = !_libraries[idx].HasNIArtwork && _libraries[idx].LocalArtPath != null;
                item.Checked = tick;
                _libraries[idx].IsChecked = tick;
            }
        }
        UpdateTickedCount();
    }

    private void UpdateTickedCount()
    {
        _tickedLabel.Text = $"{_libraries.Count(x => x.IsChecked)} Ticked";
    }

    private void UpdateFilterSummary()
    {
        _filterSummaryLabel.Text = "[Local]: image in folder | [New]: needs art | [OK]: installed in NI Resources";
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        _cleanOriginal?.Dispose();
        _finalizedTilePreview?.Dispose();
        _finalizedBannerPreview?.Dispose();
        base.OnFormClosed(e);
    }
}

internal static class ListExtensions
{
    public static bool IndexInRange<T>(this IList<T> list, int index) => index >= 0 && index < list.Count;
}
