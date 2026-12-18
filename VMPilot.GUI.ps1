# VMPilot - WPF GUI (dark, minimal)
# Spins up a fresh Hyper-V VM from a cached parent VHDX, collects the AutoPilot
# hardware hash, and optionally imports it to Intune via Microsoft Graph.
# Auto-elevates; hides host console; runs the workflow in a background runspace.

# --- Auto-elevate ---------------------------------------------------------
# Spawn the elevated child via Shell.Application.ShellExecute with show=0
# (SW_HIDE). Start-Process -WindowStyle Hidden hides the console AFTER it
# paints — produces a console flash before UAC, then another after acceptance.
# ShellExecute(verb='runas', show=0) creates the window in SW_HIDE from the
# start, so only the UAC prompt itself is visible.
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $psExe   = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
    $shell   = New-Object -ComObject Shell.Application
    try {
        $shell.ShellExecute($psExe, $argLine, '', 'runas', 0)
    } finally {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
    [Environment]::Exit(0)
}

# --- Hide host console + DWM dark title bar -------------------------------
$nativeTypes = @'
using System;
using System.Runtime.InteropServices;
public static class NativeUtil {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")]   public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("dwmapi.dll")]   public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
}
'@
try {
    Add-Type -TypeDefinition $nativeTypes -ErrorAction Stop
    $h = [NativeUtil]::GetConsoleWindow()
    if ($h -ne [IntPtr]::Zero) { [NativeUtil]::ShowWindow($h, 0) | Out-Null }
} catch { }

# --- WPF assemblies -------------------------------------------------------
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

# --- Shared dark theme ----------------------------------------------------
# One dictionary behind every window VM-Pilot shows: the main window, the
# Hyper-V prompts, the ISO wizard, the VM Cleanup dialog and every modal in
# between. Ported from Get-WindowsAutopilotImportGUICommunity's
# src\Themes\Dark.xaml so the two tools read as one family on a technician's
# bench — that theme's palette and its PrimaryButton / FieldLabel / Segment
# styles started life here in VM-Pilot, and this brings the rest home.
#
# Everything is hand-templated because WPF's stock templates are light-themed:
# a plain Background setter leaves CheckBoxes, ListBox rows and ScrollBars
# stubbornly grey-on-white, which is what made [System.Windows.MessageBox]
# look pasted-in from another decade.
#
# Deliberately NO implicit <Style TargetType="TextBlock">. An implicit TextBlock
# style also applies to the TextBlock a ContentPresenter generates for string
# content, so a Foreground or FontSize setter there silently overrides every
# button and segmented-control template — an unchecked Segment would render
# white instead of #A8A8A8. Text styling is keyed only; windows inherit
# Foreground and FontFamily from the Window element instead.
#
# StaticResource resolves backwards only, so brushes come first.
$script:ThemeToken = '<!-- @THEME@ -->'
$script:ThemeXaml = @'
    <!-- ===================== palette ===================== -->
    <SolidColorBrush x:Key="WindowBackground"   Color="#161616"/>
    <SolidColorBrush x:Key="SurfaceBackground"  Color="#1F1F1F"/>
    <SolidColorBrush x:Key="SurfaceRaised"      Color="#252525"/>
    <SolidColorBrush x:Key="SurfaceHover"       Color="#2A2A2A"/>
    <SolidColorBrush x:Key="BorderBrushSubtle"  Color="#2A2A2A"/>
    <SolidColorBrush x:Key="BorderBrushNormal"  Color="#3A3A3A"/>
    <SolidColorBrush x:Key="BorderBrushStrong"  Color="#4A4A4A"/>

    <SolidColorBrush x:Key="AccentBrush"        Color="#0078D4"/>
    <SolidColorBrush x:Key="AccentBrushHover"   Color="#1F8AE0"/>
    <SolidColorBrush x:Key="AccentBrushPressed" Color="#0061B0"/>

    <SolidColorBrush x:Key="TextPrimary"        Color="#FFFFFF"/>
    <SolidColorBrush x:Key="TextSecondary"      Color="#C0C0C0"/>
    <SolidColorBrush x:Key="TextMuted"          Color="#909090"/>
    <SolidColorBrush x:Key="TextDisabled"       Color="#707070"/>

    <SolidColorBrush x:Key="SuccessBrush"       Color="#107C41"/>
    <SolidColorBrush x:Key="SuccessBrushHover"  Color="#138A48"/>
    <SolidColorBrush x:Key="SuccessBrushPressed" Color="#0B5A2F"/>
    <SolidColorBrush x:Key="SuccessBrushLight"  Color="#1ACB5F"/>
    <SolidColorBrush x:Key="ErrorBrush"         Color="#F03A47"/>
    <SolidColorBrush x:Key="ErrorBrushHover"    Color="#FF5560"/>
    <SolidColorBrush x:Key="ErrorBrushPressed"  Color="#C92B37"/>
    <SolidColorBrush x:Key="ErrorBrushDim"      Color="#C92B37"/>

    <FontFamily x:Key="MonoFont">Cascadia Mono, Consolas, Courier New</FontFamily>

    <!-- ===================== text ===================== -->
    <!-- Uppercase micro-label above an input. -->
    <Style x:Key="FieldLabel" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource TextMuted}"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="2,0,0,8"/>
    </Style>

    <Style x:Key="DialogTitle" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="FontSize" Value="18"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>

    <Style x:Key="DialogMessage" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource TextSecondary}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,10,0,0"/>
    </Style>

    <Style x:Key="PageSubtitle" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource TextMuted}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,6,0,0"/>
    </Style>

    <Style x:Key="HintText" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="2,5,0,0"/>
    </Style>

    <Style x:Key="StepText" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#E0E0E0"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,0,0,7"/>
    </Style>

    <!-- ===================== surfaces ===================== -->
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{StaticResource SurfaceBackground}"/>
      <Setter Property="BorderBrush" Value="{StaticResource BorderBrushSubtle}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="8"/>
      <Setter Property="Padding" Value="16,14"/>
    </Style>

    <Style x:Key="Divider" TargetType="Border">
      <Setter Property="Height" Value="1"/>
      <Setter Property="Background" Value="{StaticResource BorderBrushSubtle}"/>
    </Style>

    <!-- ===================== buttons ===================== -->
    <!-- Main call to action. Dialogs re-use it at Height="36". -->
    <Style x:Key="PrimaryButton" TargetType="Button">
      <Setter Property="Background" Value="{StaticResource AccentBrush}"/>
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Height" Value="52"/>
      <Setter Property="Padding" Value="20,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource AccentBrushHover}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource AccentBrushPressed}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
                <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
                <Setter Property="Cursor" Value="Arrow"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Toolbar-sized accent button (OPEN AUTOPILOT, REMOVE SELECTED). -->
    <Style x:Key="PrimaryButtonSmall" TargetType="Button" BasedOn="{StaticResource PrimaryButton}">
      <Setter Property="Height" Value="36"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="14,0"/>
    </Style>

    <!-- Constructive/green: SETUP, BUILD VHDX FROM ISO. -->
    <Style x:Key="SuccessButton" TargetType="Button">
      <Setter Property="Background" Value="{StaticResource SuccessBrush}"/>
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Height" Value="36"/>
      <Setter Property="Padding" Value="14,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SuccessBrushHover}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SuccessBrushPressed}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
                <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
                <Setter Property="Cursor" Value="Arrow"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Neutral/outlined: CLOSE, EXIT, dialog Cancel. -->
    <Style x:Key="SecondaryButton" TargetType="Button">
      <Setter Property="Background" Value="{StaticResource SurfaceBackground}"/>
      <Setter Property="Foreground" Value="{StaticResource TextSecondary}"/>
      <Setter Property="BorderBrush" Value="{StaticResource BorderBrushNormal}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Height" Value="36"/>
      <Setter Property="Padding" Value="16,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}"
                    CornerRadius="6" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushStrong}"/>
                <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushSubtle}"/>
                <Setter Property="Cursor" Value="Arrow"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Destructive confirm inside a dialog: outlined, so it never reads as the
         safe default the way a solid button does. -->
    <Style x:Key="DangerButton" TargetType="Button" BasedOn="{StaticResource SecondaryButton}">
      <Setter Property="Foreground" Value="{StaticResource ErrorBrush}"/>
      <Setter Property="BorderBrush" Value="{StaticResource ErrorBrushDim}"/>
    </Style>

    <!-- Destructive entry point on a toolbar (CLEANUP VMs, REMOVE ALL), where the
         action still needs to be findable at a glance. -->
    <Style x:Key="DangerButtonSolid" TargetType="Button" BasedOn="{StaticResource PrimaryButtonSmall}">
      <Setter Property="Background" Value="{StaticResource ErrorBrush}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource ErrorBrushHover}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource ErrorBrushPressed}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
                <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
                <Setter Property="Cursor" Value="Arrow"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- ===================== segmented control ===================== -->
    <Style x:Key="Segment" TargetType="RadioButton">
      <Setter Property="Background" Value="{StaticResource SurfaceBackground}"/>
      <Setter Property="Foreground" Value="#A8A8A8"/>
      <Setter Property="BorderBrush" Value="{StaticResource BorderBrushNormal}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="HorizontalContentAlignment" Value="Center"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Bd" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}"
                    CornerRadius="6" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushStrong}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource AccentBrush}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
                <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource WindowBackground}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushSubtle}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- ===================== slider ===================== -->
    <!-- Track halves: accent left of the thumb, grey right. The transparent
         Grid keeps the full 40px row clickable, not just the 4px rail. -->
    <Style x:Key="SliderRail" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="IsTabStop" Value="False"/>
      <Setter Property="OverridesDefaultStyle" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton">
            <Grid Background="Transparent">
              <Border Height="4" CornerRadius="2" VerticalAlignment="Center"
                      Background="{TemplateBinding Background}"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="SliderKnob" TargetType="Thumb">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Thumb">
            <Ellipse x:Name="Knob" Width="18" Height="18" Fill="{StaticResource TextPrimary}"
                     Stroke="{StaticResource AccentBrush}" StrokeThickness="3"/>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Knob" Property="Stroke" Value="{StaticResource AccentBrushHover}"/>
              </Trigger>
              <Trigger Property="IsDragging" Value="True">
                <Setter TargetName="Knob" Property="Stroke" Value="{StaticResource AccentBrushPressed}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Whole-number slider, 40px tall to line up with the segment rows. -->
    <Style x:Key="ValueSlider" TargetType="Slider">
      <Setter Property="IsSnapToTickEnabled" Value="True"/>
      <Setter Property="IsMoveToPointEnabled" Value="True"/>
      <Setter Property="TickFrequency" Value="1"/>
      <Setter Property="SmallChange" Value="1"/>
      <Setter Property="LargeChange" Value="1"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Slider">
            <Grid Height="40" Background="Transparent">
              <Track x:Name="PART_Track">
                <Track.DecreaseRepeatButton>
                  <RepeatButton Style="{StaticResource SliderRail}" Background="{StaticResource AccentBrush}"
                                Command="{x:Static Slider.DecreaseLarge}"/>
                </Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton>
                  <RepeatButton Style="{StaticResource SliderRail}" Background="{StaticResource BorderBrushNormal}"
                                Command="{x:Static Slider.IncreaseLarge}"/>
                </Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb Style="{StaticResource SliderKnob}"/>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Current value, right-aligned on a FieldLabel's line. -->
    <Style x:Key="FieldValue" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="HorizontalAlignment" Value="Right"/>
      <Setter Property="Margin" Value="0,0,2,8"/>
    </Style>

    <!-- ===================== inputs ===================== -->
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{StaticResource SurfaceBackground}"/>
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{StaticResource BorderBrushNormal}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="14,11"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="CaretBrush" Value="{StaticResource TextPrimary}"/>
      <Setter Property="SelectionBrush" Value="{StaticResource AccentBrush}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="Bd" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}"
                    CornerRadius="6" SnapsToDevicePixels="True">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}"
                            VerticalAlignment="{TemplateBinding VerticalContentAlignment}"
                            Focusable="False"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushStrong}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource WindowBackground}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushSubtle}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- ===================== dropdown ===================== -->
    <!-- Same surface, border and radius as TextBox; the list pops up dark
         instead of in the system's light chrome. -->
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Padding" Value="12,7"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="Bd" Background="Transparent" Padding="{TemplateBinding Padding}"
                    CornerRadius="4" SnapsToDevicePixels="True">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource AccentBrush}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="MaxDropDownHeight" Value="320"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton x:Name="Toggle" Focusable="False" ClickMode="Press"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="Bd" Background="{StaticResource SurfaceBackground}"
                            BorderBrush="{StaticResource BorderBrushNormal}" BorderThickness="1"
                            CornerRadius="6" SnapsToDevicePixels="True">
                      <Path HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,14,0"
                            Data="M 0 0 L 5 5 L 10 0" Stroke="#A8A8A8" StrokeThickness="1.5"/>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True">
                        <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushStrong}"/>
                      </Trigger>
                      <Trigger Property="IsChecked" Value="True">
                        <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
                      </Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter IsHitTestVisible="False" Margin="14,0,34,0"
                                VerticalAlignment="Center" HorizontalAlignment="Left"
                                Content="{TemplateBinding SelectionBoxItem}"
                                ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
              <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True" Focusable="False"
                     IsOpen="{TemplateBinding IsDropDownOpen}" PopupAnimation="Fade">
                <Border Background="{StaticResource SurfaceBackground}"
                        BorderBrush="{StaticResource BorderBrushStrong}" BorderThickness="1"
                        CornerRadius="6" Margin="0,4,0,0" Padding="4"
                        MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}"
                        MaxHeight="{TemplateBinding MaxDropDownHeight}">
                  <ScrollViewer>
                    <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Editable dropdown: type a value or pick a recent one. Same look as the
         ComboBox above, but the border lives on the ComboBox template so it
         highlights while typing, and the text box is PART_EditableTextBox. -->
    <Style x:Key="EditableCombo" TargetType="ComboBox" BasedOn="{StaticResource {x:Type ComboBox}}">
      <Setter Property="IsEditable" Value="True"/>
      <Setter Property="Cursor" Value="IBeam"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <Border x:Name="Bd" Background="{StaticResource SurfaceBackground}"
                      BorderBrush="{StaticResource BorderBrushNormal}" BorderThickness="1"
                      CornerRadius="6" SnapsToDevicePixels="True"/>
              <TextBox x:Name="PART_EditableTextBox" Margin="1,1,34,1" Padding="13,0,0,0"
                       Background="Transparent" BorderThickness="0" VerticalContentAlignment="Center"
                       Foreground="{TemplateBinding Foreground}" FontSize="{TemplateBinding FontSize}"
                       IsReadOnly="{TemplateBinding IsReadOnly}"/>
              <ToggleButton x:Name="Toggle" HorizontalAlignment="Right" Width="34" Focusable="False" ClickMode="Press" Cursor="Hand"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border Background="Transparent">
                      <Path HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,14,0"
                            Data="M 0 0 L 5 5 L 10 0" Stroke="#A8A8A8" StrokeThickness="1.5"/>
                    </Border>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True" Focusable="False"
                     IsOpen="{TemplateBinding IsDropDownOpen}" PopupAnimation="Fade">
                <Border Background="{StaticResource SurfaceBackground}"
                        BorderBrush="{StaticResource BorderBrushStrong}" BorderThickness="1"
                        CornerRadius="6" Margin="0,4,0,0" Padding="4"
                        MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}"
                        MaxHeight="{TemplateBinding MaxDropDownHeight}">
                  <ScrollViewer>
                    <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BorderBrushStrong}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
              </Trigger>
              <Trigger Property="IsDropDownOpen" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
              </Trigger>
              <Trigger Property="HasItems" Value="False">
                <Setter TargetName="Toggle" Property="Visibility" Value="Collapsed"/>
                <Setter TargetName="PART_EditableTextBox" Property="Margin" Value="1"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Read-only monospaced block: dialog detail, VM lists, command previews.
         Selectable on purpose — the point of showing a path or a serial is that
         the tech can copy it. -->
    <Style x:Key="OutputBox" TargetType="TextBox">
      <Setter Property="Background" Value="#121212"/>
      <Setter Property="Foreground" Value="{StaticResource TextSecondary}"/>
      <Setter Property="BorderBrush" Value="{StaticResource BorderBrushSubtle}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="{StaticResource MonoFont}"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="10,8"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="IsReadOnlyCaretVisible" Value="False"/>
      <Setter Property="TextWrapping" Value="NoWrap"/>
      <Setter Property="VerticalScrollBarVisibility" Value="Auto"/>
      <Setter Property="HorizontalScrollBarVisibility" Value="Auto"/>
      <Setter Property="SelectionBrush" Value="{StaticResource AccentBrush}"/>
      <Setter Property="VerticalContentAlignment" Value="Top"/>
    </Style>

    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{StaticResource TextSecondary}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,5,0,5"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <Border x:Name="Box" Grid.Column="0" Width="18" Height="18" CornerRadius="4"
                      Background="{StaticResource SurfaceBackground}"
                      BorderBrush="{StaticResource BorderBrushNormal}" BorderThickness="1"
                      VerticalAlignment="Center" SnapsToDevicePixels="True">
                <Path x:Name="Tick" Data="M 2,6 L 6,10 L 12,2" Stroke="{StaticResource TextPrimary}"
                      StrokeThickness="2" Visibility="Collapsed"
                      HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <ContentPresenter Grid.Column="1" Margin="10,0,0,0" VerticalAlignment="Center"
                                RecognizesAccessKey="True"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Box" Property="BorderBrush" Value="{StaticResource BorderBrushStrong}"/>
                <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Box" Property="Background" Value="{StaticResource AccentBrush}"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
                <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Foreground" Value="{StaticResource TextDisabled}"/>
                <Setter TargetName="Box" Property="Background" Value="{StaticResource WindowBackground}"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="{StaticResource BorderBrushSubtle}"/>
                <Setter Property="Cursor" Value="Arrow"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- ===================== progress ===================== -->
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="6"/>
      <Setter Property="Background" Value="{StaticResource SurfaceRaised}"/>
      <Setter Property="Foreground" Value="{StaticResource AccentBrush}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border Background="{TemplateBinding Background}" CornerRadius="3"/>
              <!-- PART_Track / PART_Indicator are required by ProgressBar's
                   contract; the indeterminate animation drives PART_Indicator. -->
              <Border x:Name="PART_Track" Background="Transparent"/>
              <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}"
                      CornerRadius="3" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- ===================== scrollbar ===================== -->
    <Style x:Key="ScrollThumb" TargetType="Thumb">
      <Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Thumb">
            <Border x:Name="Bd" Background="#3A3A3A" CornerRadius="4" Margin="3,0,3,0"/>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#565656"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Width" Value="12"/>
      <Setter Property="MinWidth" Value="12"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.Thumb>
                  <Thumb Style="{StaticResource ScrollThumb}"/>
                </Track.Thumb>
                <!-- Empty repeat buttons: no classic arrow boxes, but the
                     page-scroll click targets above and below still work. -->
                <Track.DecreaseRepeatButton>
                  <RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/>
                </Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton>
                  <RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/>
                </Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="Orientation" Value="Horizontal">
                <Setter Property="Height" Value="12"/>
                <Setter Property="MinHeight" Value="12"/>
                <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollViewer">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
    </Style>

    <!-- ===================== list ===================== -->
    <!-- Stock ListBoxItem paints a system-blue selection block that survives any
         Background setter, so the row is fully templated too. -->
    <Style TargetType="ListBoxItem">
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="Padding" Value="0"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="4" Padding="{TemplateBinding Padding}"
                    SnapsToDevicePixels="True">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceRaised}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ListBox">
      <Setter Property="Background" Value="{StaticResource SurfaceBackground}"/>
      <Setter Property="Foreground" Value="{StaticResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{StaticResource BorderBrushSubtle}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="4"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Disabled"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBox">
            <Border Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}"
                    CornerRadius="6" SnapsToDevicePixels="True">
              <ScrollViewer Padding="{TemplateBinding Padding}" Focusable="False">
                <ItemsPresenter/>
              </ScrollViewer>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
'@

function Get-ThemedXaml {
    <#
    .SYNOPSIS
        A window's XAML with the shared theme spliced in.
    .DESCRIPTION
        StaticResource only resolves against resources that already exist when
        the tree is built, so merging a dictionary after XamlReader.Load is too
        late and a loose script has no pack:// URI to reference. The theme is
        therefore spliced into <Window.Resources> at the @THEME@ token before
        parsing.
    #>
    param([Parameter(Mandatory)][string]$WindowXaml)

    if ($WindowXaml -notmatch [regex]::Escape($script:ThemeToken)) {
        throw "Window XAML is missing the $script:ThemeToken token, so the theme cannot be applied."
    }
    return $WindowXaml.Replace($script:ThemeToken, $script:ThemeXaml)
}

function New-ThemedWindow {
    <#
    .SYNOPSIS
        Loads themed window XAML into a Window instance.
    #>
    param([Parameter(Mandatory)][string]$WindowXaml)

    $doc = New-Object System.Xml.XmlDocument
    $doc.LoadXml((Get-ThemedXaml -WindowXaml $WindowXaml))
    return [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
}

# --- Hyper-V startup check ------------------------------------------------
# Module ships via PSGallery; on a fresh install we can't assume Hyper-V is
# present. Detect early and offer to enable + reboot before any code path
# tries to call Get-VM.

function Show-VMPilotDialog {
    <#
    .SYNOPSIS
        Themed modal prompt. Returns 'Primary', 'Secondary' or 'Closed'.
    .DESCRIPTION
        Replaces [System.Windows.MessageBox], which renders a light-grey box
        with a system font in the middle of a dark app and cannot show
        selectable text — which matters when the message carries a path, a
        serial or a VM list the tech needs to copy.

        Layout matches Show-ApDialog in Get-WindowsAutopilotImportGUICommunity:
        title, wrapped message, optional monospaced detail block, then the
        buttons right-aligned with the confirm action last.
    .PARAMETER Detail
        Optional selectable, monospaced block below the message.
    .PARAMETER Danger
        Style the primary button as destructive (outlined red).
    #>
    param(
        [Parameter(Mandatory)] [string]$Title,
        [Parameter(Mandatory)] [string]$Message,
        [string]$Detail,
        [string]$PrimaryText   = 'OK',
        [string]$SecondaryText,
        [switch]$Danger,
        [int]$Width = 480,
        $Owner
    )
    $hasSecondary = -not [string]::IsNullOrWhiteSpace($SecondaryText)
    $primaryStyle = if ($Danger) { 'DangerButton' } else { 'PrimaryButton' }

    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$([System.Security.SecurityElement]::Escape($Title))"
        SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False"
        WindowStartupLocation="CenterScreen"
        Background="#161616" Foreground="#FFFFFF"
        FontFamily="Segoe UI Variable, Segoe UI"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    $script:ThemeToken
  </Window.Resources>
  <Grid Margin="24">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <TextBlock x:Name="DlgTitle" Grid.Row="0" Style="{StaticResource DialogTitle}"/>
    <TextBlock x:Name="DlgMessage" Grid.Row="1" Style="{StaticResource DialogMessage}"/>
    <TextBox   x:Name="DlgDetail" Grid.Row="2" Style="{StaticResource OutputBox}"
               Margin="0,14,0,0" MaxHeight="220" TextWrapping="Wrap" Visibility="Collapsed"/>
    <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
      <Button x:Name="BtnSecondary" Style="{StaticResource SecondaryButton}"
              MinWidth="110" Margin="0,0,8,0" Visibility="Collapsed"/>
      <Button x:Name="BtnPrimary" Style="{StaticResource $primaryStyle}"
              Height="36" MinWidth="130"/>
    </StackPanel>
  </Grid>
</Window>
"@
    $dlg = New-ThemedWindow -WindowXaml $x
    $dlg.Width = $Width
    if ($Owner) {
        $dlg.Owner = $Owner
        $dlg.WindowStartupLocation = 'CenterOwner'
    }

    $dlg.FindName('DlgTitle').Text   = $Title
    $dlg.FindName('DlgMessage').Text = $Message

    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        $detailBox = $dlg.FindName('DlgDetail')
        $detailBox.Text       = $Detail
        $detailBox.Visibility = 'Visible'
    }

    # DialogResult is what ShowDialog returns, and setting it closes the window.
    # Driving the close through DialogResult rather than Close() is what lets the
    # secondary button be IsCancel (Esc): WPF sets DialogResult itself for an
    # IsCancel button, and a handler that had already called Close() would then
    # be setting DialogResult on a closed window, which throws.
    $btnPrimary = $dlg.FindName('BtnPrimary')
    $btnPrimary.Content   = $PrimaryText
    $btnPrimary.IsDefault = $true
    $btnPrimary.Add_Click({ $dlg.DialogResult = $true }.GetNewClosure())

    $btnSecondary = $dlg.FindName('BtnSecondary')
    if ($hasSecondary) {
        $btnSecondary.Content    = $SecondaryText
        $btnSecondary.Visibility = 'Visible'
        $btnSecondary.IsCancel   = $true
    }

    # $null when the window was dismissed with its X rather than a button.
    $result = $dlg.ShowDialog()
    if ($result -eq $true)  { return 'Primary' }
    if ($result -eq $false) { return 'Secondary' }
    return 'Closed'
}

function Test-HyperVState {
    # Fast path #1: cmdlet present → feature is live
    if (Get-Command Get-VM -ErrorAction SilentlyContinue) { return 'Ready' }

    # Fast path #2: SKU check via WMI is sub-second. Pro / Enterprise /
    # Education / Workstations / Server all support Hyper-V; Home does not.
    # We prefer this over Get-WindowsOptionalFeature (which calls DISM and
    # routinely takes 15-45 seconds per feature lookup) and treat any
    # supported SKU as 'Disabled' if the cmdlet check above came back empty.
    # The enable step will surface any real DISM error if our assumption is
    # wrong — that's a 1-second cost vs. 45 seconds of unconditional probing.
    try {
        $caption = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption
        if ($caption -notmatch 'Home' -and
            $caption -match 'Pro|Enterprise|Education|Workstation|Server') {
            return 'Disabled'
        }
    } catch { }

    return 'NotAvailable'
}

function Invoke-ProcessWithProgress {
    # Shows a progress dialog while a child process runs. A DispatcherTimer
    # polls it so the indeterminate progress bar keeps animating. Returns
    # @{ Success = bool; Error = string }; success is any of -SuccessCodes.
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$Message,
        [Parameter(Mandatory)][string]$FilePath,
        [string]$Arguments,
        [int[]]$SuccessCodes = @(0),
        $Owner
    )
    $titleX   = [Security.SecurityElement]::Escape($Title)
    $messageX = [Security.SecurityElement]::Escape($Message)
    $startAt  = if ($Owner) { 'CenterOwner' } else { 'CenterScreen' }
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$titleX" Width="440" SizeToContent="Height"
        WindowStartupLocation="$startAt"
        Background="#161616" Foreground="#FFFFFF"
        FontFamily="Segoe UI Variable, Segoe UI" ResizeMode="NoResize"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    $script:ThemeToken
  </Window.Resources>
  <Grid Margin="24">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <TextBlock Grid.Row="0" Text="$titleX" Style="{StaticResource DialogTitle}"/>
    <TextBlock Grid.Row="1" Style="{StaticResource DialogMessage}" Margin="0,10,0,18"
               Text="$messageX"/>
    <ProgressBar Grid.Row="2" IsIndeterminate="True"/>
  </Grid>
</Window>
"@
    $dlg = New-ThemedWindow -WindowXaml $x
    if ($Owner) { $dlg.Owner = $Owner }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName               = $FilePath
    $psi.Arguments              = $Arguments
    $psi.UseShellExecute        = $false
    $psi.RedirectStandardError  = $true
    $psi.RedirectStandardOutput = $true
    $psi.CreateNoWindow         = $true
    $proc = [System.Diagnostics.Process]::Start($psi)

    $script:__enableResult = $null
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(500)
    $timer.Add_Tick({
        if ($proc.HasExited) {
            $timer.Stop()
            $stdoutText = $proc.StandardOutput.ReadToEnd().Trim()
            $stderrText = $proc.StandardError.ReadToEnd().Trim()
            if ($proc.ExitCode -in $SuccessCodes) {
                $script:__enableResult = @{ Success = $true; Error = $null }
            } else {
                $combined = (($stderrText, $stdoutText) -join "`n").Trim()
                $errMsg = if ($combined) { $combined } else { "$(Split-Path -Leaf $FilePath) exit code $($proc.ExitCode)" }
                $script:__enableResult = @{ Success = $false; Error = $errMsg }
            }
            $dlg.Close()
        }
    })
    $timer.Start()

    [void]$dlg.ShowDialog()
    return $script:__enableResult
}

function Invoke-EnableHyperVWithProgress {
    # Call dism.exe directly. The PowerShell Enable-WindowsOptionalFeature
    # cmdlet relies on DISM COM components that are sometimes misregistered
    # on IT-managed Enterprise machines (HRESULT 0x80040154 "Class not
    # registered"). dism.exe is a native binary that does the same work
    # without that dependency. Exit codes: 0 = success, 3010 = success +
    # reboot required (which is exactly what we expect for Hyper-V enable).
    Invoke-ProcessWithProgress -Title 'Enabling Hyper-V' `
        -Message "This takes about a minute. Please don't close this window." `
        -FilePath (Join-Path $env:WINDIR 'System32\dism.exe') `
        -Arguments '/Online /Enable-Feature /FeatureName:Microsoft-Hyper-V-All /All /NoRestart /Quiet' `
        -SuccessCodes 0, 3010
}

function New-VMPilotExternalSwitchInteractive {
    # One prompt naming the adapter and warning about the network drop, then
    # New-VMSwitch in a child Windows PowerShell so the progress dialog keeps
    # painting while Hyper-V rebinds the adapter. Returns the new switch's
    # name, or $null when declined or failed (failures are shown).
    # -Intro leads the prompt (the launch check says why it's asking).
    param([string]$Intro, [string]$DeclineText = 'CANCEL', $Owner)
    $name = $VMPilotExternalSwitchName
    $nic  = Get-VMPilotUplinkAdapter
    if (-not $nic) {
        [void](Show-VMPilotDialog -Title 'No network adapter' -Owner $Owner -Width 520 `
            -Message ("$Intro`n`nVM-Pilot couldn't find a connected network adapter to share with VMs. Connect this PC to a network, or create a switch in Hyper-V Manager.".Trim()))
        return $null
    }
    $msg = ("$Intro`n`n" +
            "VM-Pilot will create an External switch named '$name' on $($nic.Name) ($($nic.InterfaceDescription)), so VMs reach the internet through your network.`n`n" +
            "This PC's network drops for a few seconds while Hyper-V moves the adapter onto the switch. Let any upload or call finish first.").Trim()
    $ans = Show-VMPilotDialog -Title 'Create a network switch?' -Message $msg -Owner $Owner -Width 540 `
               -PrimaryText 'CREATE SWITCH' -SecondaryText $DeclineText
    if ($ans -ne 'Primary') { return $null }

    # Errors go to stderr as plain text, and progress is off: with its
    # streams redirected, Windows PowerShell writes progress and errors to
    # stderr as CLIXML, which is unreadable in the dialog.
    $cmd = "`$ProgressPreference = 'SilentlyContinue'; try { New-VMSwitch -Name '$($name -replace "'", "''")' -NetAdapterName '$($nic.Name -replace "'", "''")' -AllowManagementOS `$true -ErrorAction Stop | Out-Null } " +
           "catch { [Console]::Error.WriteLine(`$_.Exception.Message); exit 1 }"
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $r = Invoke-ProcessWithProgress -Title 'Creating network switch' -Owner $Owner `
             -Message "Creating '$name' on $($nic.Name). The network drops for a few seconds." `
             -FilePath (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') `
             -Arguments "-NoProfile -NonInteractive -EncodedCommand $enc"
    if (-not $r -or -not $r.Success) {
        [void](Show-VMPilotDialog -Title 'Switch not created' -Owner $Owner -Width 620 `
            -Message 'Hyper-V could not create the switch. Its output is below.' `
            -Detail $(if ($r) { $r.Error } else { 'Unknown error.' }))
        return $null
    }
    $name
}

switch (Test-HyperVState) {
    'Ready' { } # continue to main GUI
    'NotAvailable' {
        [void](Show-VMPilotDialog -Title 'Hyper-V Not Available' `
            -Message ("Hyper-V isn't available on this edition of Windows. " +
                      "VM-Pilot requires Windows 10/11 Pro, Enterprise, or Education.`r`n`r`n" +
                      "Windows Home does not include Hyper-V.") `
            -PrimaryText 'OK')
        [Environment]::Exit(1)
    }
    'EnablePending' {
        $r = Show-VMPilotDialog -Title 'Reboot Required' `
            -Message "Hyper-V is enabled but a reboot is required before VM-Pilot can use it. Reboot now?" `
            -PrimaryText 'REBOOT NOW' -SecondaryText 'REBOOT LATER'
        if ($r -eq 'Primary') { Restart-Computer -Force }
        [Environment]::Exit(0)
    }
    'Disabled' {
        $r = Show-VMPilotDialog -Title 'Hyper-V Required' `
            -Message ("VM-Pilot needs Hyper-V to create virtual machines, but it's not enabled on this machine.`r`n`r`n" +
                      "Enable it now? A reboot is required after enable.") `
            -PrimaryText 'ENABLE HYPER-V' -SecondaryText 'CANCEL'
        if ($r -ne 'Primary') { [Environment]::Exit(0) }

        $result = Invoke-EnableHyperVWithProgress
        if (-not $result -or -not $result.Success) {
            $msg = if ($result) { $result.Error } else { 'Unknown error.' }
            [void](Show-VMPilotDialog -Title 'Enable Failed' `
                -Message 'dism.exe could not enable the Hyper-V feature. Its output is below.' `
                -Detail $msg -PrimaryText 'OK' -Width 620)
            [Environment]::Exit(1)
        }

        $r = Show-VMPilotDialog -Title 'Hyper-V Enabled' `
            -Message ("Hyper-V has been enabled successfully. A reboot is required to complete the installation.`r`n`r`n" +
                      "After reboot, run Start-VMPilot again to launch the GUI.`r`n`r`nReboot now?") `
            -PrimaryText 'REBOOT NOW' -SecondaryText 'REBOOT LATER'
        if ($r -eq 'Primary') { Restart-Computer -Force }
        [Environment]::Exit(0)
    }
}

# --- Constants ------------------------------------------------------------
# NB: there is no module-wide boot source — the parent VHDX is per-release
# (C:\VMs\Win11-<release>.vhdx) and resolved in Start-Workflow from the WIN
# RELEASE selection.
# Prefer the builder vendored in the module folder; fall back to the legacy
# C:\Tools\WinVHDX\ location for users who installed the script there before
# the module wrapper existed.
$script:BuilderScript      = $(
    $localBuilder  = Join-Path $PSScriptRoot 'Get-Win11VHDX.ps1'
    $legacyBuilder = 'C:\Tools\WinVHDX\Get-Win11VHDX.ps1'
    if     (Test-Path $localBuilder)  { $localBuilder }
    elseif (Test-Path $legacyBuilder) { $legacyBuilder }
    else                              { $localBuilder }
)
$script:VMPath             = 'C:\VMs'
# Release table, language list and parent naming -- shared with the builder
# so both always agree on what a parent VHDX is called.
. (Join-Path $PSScriptRoot 'VMPilotMediaCatalog.ps1')
# Settings, parent build records, which VMs are VM-Pilot's, reset and update
# checks -- shared with the builder and Reset-VMPilot.ps1.
. (Join-Path $PSScriptRoot 'VMPilotState.ps1')
$script:CatalogDirs        = @((Join-Path $PSScriptRoot 'catalogs'), $VMPilotPaths.Catalogs)
$script:Settings           = Get-VMPilotSettings
$script:FilesToCopy        = @('C:\Autopilot CSV Collection\AutoPilotHWID-Collection.bat')
$script:SearchPattern      = 'AutoPilotHWID*'   # Offline v1 — hash CSV
$script:SearchPatternV2    = 'AutoPilotID*'     # Offline v2 — identifier CSV
$script:SourceFolder       = 'HWID'
# Online mode injects ONE entry point: C:\import.bat. It installs the
# Get-WindowsAutopilotImportGUICommunity script from PSGallery and runs it —
# a single self-contained GUI that covers AutoPilot v1 (hardware hash) and v2
# (Device preparation identifier), so the VM needs no other pre-injected files.
$script:ImportScriptName = 'Get-WindowsAutopilotImportGUICommunity'
$script:ImportBatInVM    = 'import.bat'   # lands at C:\import.bat
$script:CollectScriptInVM    = 'VMPilotCollect.ps1'                      # Offline: lands at C:\<this>, called by SetupComplete.cmd
$script:IntuneAutopilotUrl   = 'https://intune.microsoft.com/#view/Microsoft_Intune_Enrollment/AutopilotDevices.ReactView/filterOnManualRemediationRequired~/false'

# --- Network switch check -------------------------------------------------
# Runs after the Hyper-V check, in the same spirit: silent when a switch can
# reach the internet (Default Switch, an External one, or the one picked in
# Settings), otherwise offer to create an External switch. NOT NOW carries
# on; a run then stops with a pointer to Settings. If Hyper-V can't be
# queried at all, skip quietly and let the run report it.
try {
    $launchSwitches = @(Get-VMPilotSwitches)
    if (-not (Resolve-VMPilotSwitch -Preferred $script:Settings.Switch -Switches $launchSwitches)) {
        $why = if ($launchSwitches) { "None of this PC's Hyper-V switches can reach the internet: $(@($launchSwitches.Label) -join ', ')." }
               else { "This PC has no Hyper-V network switch." }
        $new = New-VMPilotExternalSwitchInteractive -DeclineText 'NOT NOW' `
                   -Intro "$why VMs need the internet for AutoPilot. You can also choose a switch later in Settings."
        if ($new) { $script:Settings.Switch = $new; Save-VMPilotSettings $script:Settings }
    }
} catch { }

# --- XAML -----------------------------------------------------------------
$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="VM-Pilot"
        Width="600" Height="940"
        WindowStartupLocation="CenterScreen"
        Background="#161616"
        Foreground="#FFFFFF"
        FontFamily="Segoe UI Variable, Segoe UI"
        ResizeMode="CanMinimize"
        UseLayoutRounding="True"
        TextOptions.TextFormattingMode="Display"
        TextOptions.TextRenderingMode="ClearType">

  <Window.Resources>
    $script:ThemeToken
  </Window.Resources>

  <Grid Margin="32,28,32,28">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/> <!-- Title -->
      <RowDefinition Height="Auto"/> <!-- Mode + Language -->
      <RowDefinition Height="Auto"/> <!-- Windows release -->
      <RowDefinition Height="Auto"/> <!-- VM name -->
      <RowDefinition Height="Auto"/> <!-- CPU/RAM -->
      <RowDefinition Height="Auto"/> <!-- Online-only fields -->
      <RowDefinition Height="Auto"/> <!-- Button -->
      <RowDefinition Height="Auto"/> <!-- Divider -->
      <RowDefinition Height="*"/>    <!-- Status + result -->
    </Grid.RowDefinitions>

    <!-- Title -->
    <Grid Grid.Row="0" Margin="0,0,0,22">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <StackPanel Grid.Column="0">
        <TextBlock Text="VM-Pilot" FontSize="26" FontWeight="SemiBold"/>
        <TextBlock Text="Spin up a Hyper-V VM and collect its AutoPilot hash or device identifier." Foreground="#909090" FontSize="13" Margin="0,6,0,0"/>
      </StackPanel>
      <!-- Settings: E713 is the gear in Segoe Fluent Icons (Windows 11) and
           Segoe MDL2 Assets (Windows 10). -->
      <Button Grid.Column="1" x:Name="SettingsButton" ToolTip="Settings" Cursor="Hand"
              VerticalAlignment="Top" Margin="12,2,0,0" Width="36" Height="36" Focusable="False">
        <Button.Template>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="6">
              <TextBlock x:Name="Glyph" Text="&#xE713;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets"
                         FontSize="18" Foreground="#A8A8A8" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHover}"/>
                <Setter TargetName="Glyph" Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Button.Template>
      </Button>
    </Grid>

    <!-- Mode (left) + Language (right) -->
    <Grid Grid.Row="1" Margin="0,0,0,18">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="20"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <StackPanel Grid.Column="0">
        <TextBlock Text="MODE" Style="{StaticResource FieldLabel}"/>
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <RadioButton Grid.Column="0" x:Name="ModeOffline" GroupName="Mode" Content="Offline" IsChecked="True" Style="{StaticResource Segment}"/>
          <RadioButton Grid.Column="2" x:Name="ModeOnline"  GroupName="Mode" Content="Online"  Style="{StaticResource Segment}"/>
        </Grid>
      </StackPanel>

      <!-- Filled from Microsoft's catalog by Update-LanguageList, so it lists
           exactly the languages that can be downloaded. -->
      <StackPanel Grid.Column="2">
        <TextBlock Text="LANGUAGE" Style="{StaticResource FieldLabel}"/>
        <ComboBox x:Name="LanguageBox"/>
      </StackPanel>
    </Grid>

    <!-- Windows release: full width so four releases fit. Segment names are
         "Rel" + the release key with '-' as '_' (see Get-SelectedRelease). -->
    <StackPanel Grid.Row="2" Margin="0,0,0,18">
        <TextBlock Text="WINDOWS RELEASE" Style="{StaticResource FieldLabel}"/>
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <RadioButton Grid.Column="0" x:Name="Rel26H2" GroupName="Release" Content="Win11 26H2" Style="{StaticResource Segment}"/>
          <RadioButton Grid.Column="2" x:Name="Rel25H2" GroupName="Release" Content="Win11 25H2" IsChecked="True" Style="{StaticResource Segment}"/>
          <RadioButton Grid.Column="4" x:Name="Rel24H2" GroupName="Release" Content="Win11 24H2" Style="{StaticResource Segment}"/>
          <RadioButton Grid.Column="6" x:Name="RelWin10_22H2" GroupName="Release" Content="Win10 22H2" Style="{StaticResource Segment}"
                       ToolTip="Final Windows 10 release (December 2023 media). Windows 10 support ended October 2025."/>
        </Grid>
        <!-- Same column layout as the segments above, so the indicator can sit
             directly under whichever release is selected. Update-ReleaseStatus
             moves it by setting Grid.Column. Without that the indicator never
             appears to react when both releases are built, because "Ready" and
             a green dot look identical for either one. -->
        <Grid Margin="0,7,0,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <StackPanel x:Name="ReleaseStatusPanel" Grid.Column="2" Orientation="Horizontal"
                      HorizontalAlignment="Center">
            <Ellipse x:Name="ReleaseDot" Width="10" Height="10" VerticalAlignment="Center"/>
            <TextBlock x:Name="ReleaseStatus" FontSize="11" Margin="6,0,0,0"
                       VerticalAlignment="Center" Foreground="#9A9A9A" Text=""/>
          </StackPanel>
        </Grid>
    </StackPanel>

    <!-- VM name -->
    <StackPanel Grid.Row="3" Margin="0,0,0,18">
      <TextBlock Text="VM NAME" Style="{StaticResource FieldLabel}"/>
      <TextBox x:Name="VMNameBox" Text="ME1"/>
    </StackPanel>

    <!-- CPU/RAM -->
    <Grid Grid.Row="4" Margin="0,0,0,18">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="20"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- Host memory and disk, painted by Update-HostStatus: green when
           there's room, amber when the VM or a parent build won't fit. -->
      <StackPanel Grid.Row="1" Grid.ColumnSpan="3" Orientation="Horizontal" Margin="2,4,0,0">
        <Ellipse x:Name="RamDot" Width="8" Height="8" VerticalAlignment="Center"/>
        <TextBlock x:Name="RamStatus" FontSize="11" Margin="6,0,18,0" VerticalAlignment="Center" Foreground="#9A9A9A"/>
        <Ellipse x:Name="DiskDot" Width="8" Height="8" VerticalAlignment="Center"/>
        <TextBlock x:Name="DiskStatus" FontSize="11" Margin="6,0,0,0" VerticalAlignment="Center" Foreground="#9A9A9A"/>
      </StackPanel>

      <!-- Maximums are set from the host at startup (cores; RAM less 2 GB). -->
      <StackPanel Grid.Column="0">
        <Grid>
          <TextBlock Text="CPU CORES" Style="{StaticResource FieldLabel}"/>
          <TextBlock Text="{Binding Value, ElementName=CpuSlider, StringFormat={}{0:0}}" Style="{StaticResource FieldValue}"/>
        </Grid>
        <Slider x:Name="CpuSlider" Minimum="1" Maximum="4" Value="2" Style="{StaticResource ValueSlider}"/>
      </StackPanel>

      <StackPanel Grid.Column="2">
        <Grid>
          <TextBlock Text="RAM" Style="{StaticResource FieldLabel}"/>
          <TextBlock Text="{Binding Value, ElementName=RamSlider, StringFormat='{}{0:0} GB'}" Style="{StaticResource FieldValue}"/>
        </Grid>
        <Slider x:Name="RamSlider" Minimum="4" Maximum="16" Value="4" Style="{StaticResource ValueSlider}"/>
      </StackPanel>
    </Grid>

    <!-- Offline-only fields (toggled by Update-ModeUI). Online mode picks its
         AutoPilot version and group tag inside the VM instead: run import.bat
         at the OOBE Shift+F10 prompt and choose v1 or v2 in that GUI. -->
    <!-- Version and group tag share a row, like MODE | LANGUAGE: stacked,
         they pushed the result area below the bottom buttons. -->
    <Grid Grid.Row="5" x:Name="OfflinePanel" Margin="0,0,0,18">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="20"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <StackPanel Grid.Column="0">
        <TextBlock Text="AUTOPILOT VERSION" Style="{StaticResource FieldLabel}"/>
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="6"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <RadioButton Grid.Column="0" x:Name="ApV1" GroupName="ApVersion" Content="v1 Hash" IsChecked="True" Style="{StaticResource Segment}"/>
          <RadioButton Grid.Column="2" x:Name="ApV2" GroupName="ApVersion" Content="v2 Identifier" Style="{StaticResource Segment}"/>
        </Grid>
      </StackPanel>

      <!-- v1 only: identifier imports have no group tag. -->
      <StackPanel Grid.Column="2" x:Name="GroupTagPanel">
        <TextBlock Text="GROUP TAG (OPTIONAL)" Style="{StaticResource FieldLabel}"/>
        <!-- Type a tag, or pick one of the recent ones (Settings.GroupTags). -->
        <ComboBox x:Name="GroupTagBox" Style="{StaticResource EditableCombo}"/>
      </StackPanel>
    </Grid>

    <!-- Primary button -->
    <Button Grid.Row="6" x:Name="RunButton" Content="CREATE VM &amp; COLLECT HWID" Style="{StaticResource PrimaryButton}" Margin="0,4,0,16"/>

    <!-- Divider -->
    <Border Grid.Row="7" Height="1" Background="#2A2A2A" Margin="0,0,0,16"/>

    <!-- Status + progress (top) + completion/serial (centered) + Cleanup link (bottom).
         Where the CSV was saved is reported in a popup (Show-CollectedDialog),
         not here, so this area only has to fit Complete + the serial. -->
    <Grid Grid.Row="8">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <StackPanel Grid.Row="0">
        <TextBlock x:Name="StatusText"
                   Text=""
                   FontSize="14"
                   Foreground="#FFFFFF"
                   Margin="0,0,0,12"
                   TextWrapping="Wrap"/>
        <ProgressBar x:Name="ActivityBar" Height="4" IsIndeterminate="True" Visibility="Collapsed"/>
      </StackPanel>

      <!-- Center stack: Complete (or red error) + the serial number block -->
      <StackPanel Grid.Row="1" VerticalAlignment="Center" HorizontalAlignment="Center">
        <TextBlock x:Name="CompletedIcon" Text="Complete"
                   FontSize="26" FontWeight="SemiBold" Foreground="#1ACB5F"
                   HorizontalAlignment="Center" TextAlignment="Center"
                   Padding="0,2,0,4"
                   Visibility="Collapsed"/>

        <TextBlock x:Name="ResultText" Text=""
                   FontSize="13" Foreground="#F03A47" TextWrapping="Wrap"
                   HorizontalAlignment="Center" TextAlignment="Center"
                   Visibility="Collapsed"/>

        <!-- DEVICE SERIAL block: shown alongside Complete, auto-copied to clipboard -->
        <StackPanel x:Name="SerialPanel" Visibility="Collapsed" Margin="0,10,0,0">
          <TextBlock Text="DEVICE SERIAL · COPIED TO CLIPBOARD" Style="{StaticResource FieldLabel}" HorizontalAlignment="Center"/>
          <TextBlock x:Name="SerialText" FontSize="14"
                     FontFamily="Cascadia Mono, Consolas, Courier New"
                     Foreground="#FFFFFF" HorizontalAlignment="Center" Margin="0,4,0,0"/>
        </StackPanel>
      </StackPanel>

      <!-- Bottom row: Open AutoPilot (left, blue) | Cleanup VMs (red) + Exit (gray) on right. -->
      <Grid Grid.Row="2" Margin="0,12,0,0">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>

        <!-- These columns are Auto, so the row sizes to its buttons rather than
             being clipped to the content area. The old widths summed to 530px
             inside a ~532px area, leaving 2px of slack: EXIT ended up flush
             against the window frame instead of on the 24px margin, and any
             growth (a longer SETUP label, bigger text) pushed it off the edge.
             These MinWidths total ~492px, so the slack lands in the * column
             between the two groups and EXIT stays on the margin.
             EXIT also pins FontSize to 12, because SecondaryButton defaults to
             13, which made it the odd one out in this row. -->
        <StackPanel Grid.Column="0" Orientation="Horizontal">
          <Button x:Name="IntuneButton" Content="OPEN AUTOPILOT" MinWidth="140"
                  Style="{StaticResource PrimaryButtonSmall}"/>
          <Button x:Name="IsoWizardButton" Content="SETUP" MinWidth="132" Margin="8,0,0,0"
                  Style="{StaticResource SuccessButton}"/>
        </StackPanel>

        <Button Grid.Column="2" x:Name="CleanupButton" Content="CLEANUP VMs" MinWidth="124"
                Style="{StaticResource DangerButtonSolid}"/>

        <Button Grid.Column="3" x:Name="ExitButton" Content="EXIT" MinWidth="80" FontSize="12"
                Margin="8,0,0,0" Style="{StaticResource SecondaryButton}"/>
      </Grid>
    </Grid>
  </Grid>
</Window>
"@

$window = New-ThemedWindow -WindowXaml $xaml

$VMNameBox      = $window.FindName('VMNameBox')
$RunButton      = $window.FindName('RunButton')
$StatusText     = $window.FindName('StatusText')
$ActivityBar    = $window.FindName('ActivityBar')
$ResultText     = $window.FindName('ResultText')
$CompletedIcon  = $window.FindName('CompletedIcon')
$ModeOffline    = $window.FindName('ModeOffline')
$ModeOnline     = $window.FindName('ModeOnline')
$GroupTagBox    = $window.FindName('GroupTagBox')
$GroupTagPanel  = $window.FindName('GroupTagPanel')
$OfflinePanel   = $window.FindName('OfflinePanel')
$ApV1           = $window.FindName('ApV1')
$ApV2           = $window.FindName('ApV2')
$SerialPanel    = $window.FindName('SerialPanel')
$SerialText     = $window.FindName('SerialText')
$CleanupButton    = $window.FindName('CleanupButton')
$IntuneButton     = $window.FindName('IntuneButton')
$IsoWizardButton  = $window.FindName('IsoWizardButton')
$ExitButton       = $window.FindName('ExitButton')
$LanguageBox      = $window.FindName('LanguageBox')
$ReleaseStatus      = $window.FindName('ReleaseStatus')
$ReleaseDot         = $window.FindName('ReleaseDot')
$ReleaseStatusPanel = $window.FindName('ReleaseStatusPanel')
$CpuSlider          = $window.FindName('CpuSlider')
$RamSlider          = $window.FindName('RamSlider')
$RamDot             = $window.FindName('RamDot')
$RamStatus          = $window.FindName('RamStatus')
$DiskDot            = $window.FindName('DiskDot')
$DiskStatus         = $window.FindName('DiskStatus')

# Slider ranges come from this host: up to every logical core, and up to its
# RAM less 2 GB so the host keeps something. Windows 11 needs 4 GB, so RAM
# never goes below that even on a small host.
$CpuSlider.Maximum = [Math]::Max(1, [Environment]::ProcessorCount)
try {
    $hostRamGB = [Math]::Floor((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB)
    $RamSlider.Maximum = [Math]::Max(4, $hostRamGB - 2)
} catch { }

# --- Dark title bar (DWM immersive dark mode) -----------------------------
$window.Add_SourceInitialized({
    try {
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $window).Handle
        $useDark = 1
        $r = [NativeUtil]::DwmSetWindowAttribute($hwnd, 20, [ref]$useDark, 4)
        if ($r -ne 0) { [NativeUtil]::DwmSetWindowAttribute($hwnd, 19, [ref]$useDark, 4) | Out-Null }
    } catch { }
})

# --- Mode toggle: swap button label + show/hide the Offline-only fields ----
# Offline also picks the AutoPilot version here; v2 collects an identifier
# (Manufacturer,Model,Serial), which has no group tag, so that field hides.
function Update-ModeUI {
    if ($ModeOnline.IsChecked) {
        $RunButton.Content        = 'CREATE VM'
        $OfflinePanel.Visibility  = 'Collapsed'
    } else {
        $OfflinePanel.Visibility  = 'Visible'
        if ($ApV2.IsChecked) {
            $RunButton.Content        = 'CREATE VM & COLLECT IDENTIFIER'
            $GroupTagPanel.Visibility = 'Collapsed'
        } else {
            $RunButton.Content        = 'CREATE VM & COLLECT HWID'
            $GroupTagPanel.Visibility = 'Visible'
        }
    }
}
$ModeOffline.Add_Checked({ Update-ModeUI })
$ModeOnline.Add_Checked({ Update-ModeUI })
$ApV1.Add_Checked({ Update-ModeUI })
$ApV2.Add_Checked({ Update-ModeUI })
Update-ModeUI   # apply initial state (Offline + v1 → Group Tag visible)

# --- UI helpers -----------------------------------------------------------
function Set-Status {
    param([string]$Text)
    $window.Dispatcher.Invoke([Action]{ $StatusText.Text = $Text })
}
function Set-Result {
    # Error/warning text. Hides the success icon if it was showing.
    param([string]$Text, [string]$Color = '#F03A47')
    $window.Dispatcher.Invoke([Action]{
        $CompletedIcon.Visibility = 'Collapsed'
        $ResultText.Text          = $Text
        $ResultText.Foreground    = $Color
        $ResultText.Visibility    = 'Visible'
    })
}
function Set-Done {
    # Success state: drawn checkmark icon, no verbose text.
    $window.Dispatcher.Invoke([Action]{
        $StatusText.Text          = ''
        $ResultText.Text          = ''
        $ResultText.Visibility    = 'Collapsed'
        $CompletedIcon.Visibility = 'Visible'
    })
}
function Hide-CompletedIcon {
    $window.Dispatcher.Invoke([Action]{
        $CompletedIcon.Visibility = 'Collapsed'
        $SerialPanel.Visibility   = 'Collapsed'
        $SerialText.Text          = ''
    })
}
function Update-GroupTagList {
    # Recent tags into the GROUP TAG dropdown, keeping whatever is typed.
    $text = $GroupTagBox.Text
    $GroupTagBox.Items.Clear()
    foreach ($t in @($script:Settings.GroupTags)) { if ($t) { [void]$GroupTagBox.Items.Add("$t") } }
    $GroupTagBox.Text = $text
}
function Add-RecentGroupTag {
    # Newest first, no duplicates (tags compare case-insensitively), ten kept.
    param([Parameter(Mandatory)][string]$Tag)
    $script:Settings.GroupTags = @(@($Tag) + @($script:Settings.GroupTags | Where-Object { $_ -and $_ -ne $Tag }) | Select-Object -First 10)
    Save-VMPilotSettings $script:Settings
    Update-GroupTagList
}

function Show-Serial {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return }
    $window.Dispatcher.Invoke([Action]{
        $SerialText.Text         = $Value
        $SerialPanel.Visibility  = 'Visible'
        try { [System.Windows.Clipboard]::SetText($Value) } catch { }
    })
}

# The checked WIN RELEASE segment. Order matches the segments left to right, which follow $VMPilotReleases.
# A segment is named "Rel" + the key with '-' as '_' (XAML names can't hold
# '-'), e.g. Win10-22H2 -> RelWin10_22H2.
$script:SupportedReleases = @($VMPilotReleases.Keys)
function Get-SelectedRelease {
    foreach ($r in $script:SupportedReleases) {
        $rb = $window.FindName('Rel' + ($r -replace '-', '_'))
        if ($rb -and $rb.IsChecked) { return $r }
    }
    return '25H2'
}

# LANGUAGE holds ComboBoxItems: Content is Microsoft's language name, Tag the
# catalog code (en-us). en-us is the default.
function Get-SelectedLanguage {
    $item = $LanguageBox.SelectedItem
    if ($item -and $item.Tag) { return [string]$item.Tag }
    return 'en-us'
}

# Refill LANGUAGE from the selected release's catalog, keeping the current
# choice when that release offers it. Every release currently publishes the
# same 38 languages, but the list comes from the catalog rather than assuming.
function Update-LanguageList {
    # -Prefer picks a language explicitly (restoring saved choices);
    # otherwise the current one is kept when the release offers it.
    param([string]$Prefer)
    $keep  = if ($Prefer) { $Prefer } else { Get-SelectedLanguage }
    $langs = @()
    try { $langs = @(Get-VMPilotMediaLanguages -Release (Get-SelectedRelease) -CatalogDir $script:CatalogDirs) } catch { }
    if (-not $langs) { $langs = @([pscustomobject]@{ Code = 'en-us'; Name = 'English (United States)' }) }

    $script:UpdatingLanguages = $true
    try {
        $LanguageBox.Items.Clear()
        foreach ($l in $langs) {
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = $l.Name
            $item.Tag     = $l.Code
            [void]$LanguageBox.Items.Add($item)
        }
        $pick = @($LanguageBox.Items) | Where-Object { $_.Tag -eq $keep } | Select-Object -First 1
        if (-not $pick) { $pick = @($LanguageBox.Items) | Where-Object { $_.Tag -eq 'en-us' } | Select-Object -First 1 }
        $LanguageBox.SelectedItem = $pick
    } finally { $script:UpdatingLanguages = $false }
}

# Where the selected release + language's parent lives. Named by the shared
# catalog helper: en-us keeps Win11-<release>.vhdx, anything else gets a
# language suffix.
function Get-ParentVhdxPath {
    param([string]$Release = (Get-SelectedRelease), [string]$Language = (Get-SelectedLanguage))
    Join-Path $script:VMPath (Get-VMPilotParentVhdxName -Release $Release -Language $Language)
}

# Each release + language has its own parent VHDX, and which one SETUP will
# build is otherwise invisible -- you could sit on 24H2 with no 24H2 parent and
# get no hint until the build kicked off. So: say whether the selected parent
# is ready, and name the release on the SETUP button itself. Call this
# whenever the selection changes or a parent VHDX may have appeared/disappeared.
# Update state per parent, memoised: it parses a catalog XML, and the status
# is redrawn on every selection change. Cleared whenever the catalog or a
# parent may have changed (launch check, wizard, reset).
$script:UpdateStateCache = @{}
function Get-ParentUpdateState {
    param([Parameter(Mandatory)][string]$VhdxPath)
    if (-not $script:UpdateStateCache.ContainsKey($VhdxPath)) {
        $script:UpdateStateCache[$VhdxPath] = try { Get-VMPilotUpdateState -VhdxPath $VhdxPath -CatalogDir $script:CatalogDirs }
                                              catch { [pscustomobject]@{ State = 'Unknown'; Current = $null; Latest = $null } }
    }
    $script:UpdateStateCache[$VhdxPath]
}

function Update-ReleaseStatus {
    $rel   = Get-SelectedRelease
    $lang  = Get-SelectedLanguage
    $vhdx  = Get-ParentVhdxPath -Release $rel -Language $lang
    $label = $VMPilotReleases[$rel].Label
    $IsoWizardButton.Content = "SETUP $label"

    # Park the indicator under the selected segment. Release N sits in column
    # 2N (the odd columns are the 6px gutters), matching the segment grid above.
    $idx = [array]::IndexOf($script:SupportedReleases, $rel)
    [System.Windows.Controls.Grid]::SetColumn($ReleaseStatusPanel, 2 * [Math]::Max($idx, 0))
    $upd = if ((Test-Path $vhdx -PathType Leaf) -and $script:Settings.CheckForUpdates) { Get-ParentUpdateState $vhdx } else { $null }
    if ($upd -and $upd.State -eq 'UpdateAvailable') {
        # Amber, not red: the parent still works, it's just older media.
        $ReleaseDot.Fill    = '#E3B341'
        $ReleaseStatus.Text = 'Update available'
        $IsoWizardButton.Content = "UPDATE $label"
        $tip = "$vhdx`nBuilt from $($upd.Current) - Microsoft now has $($upd.Latest).`nUPDATE $label rebuilds it from the newer media."
    } elseif (Test-Path $vhdx -PathType Leaf) {
        $ReleaseDot.Fill    = '#3FB950'
        $ReleaseStatus.Text = 'Ready'
        $tip = switch ($upd.State) {
            'Current' { "$vhdx`nBuild $($upd.Current) - the newest Microsoft offers." }
            'Unknown' { "$vhdx`nBuild not recorded (built before VM-Pilot tracked builds), so updates can't be checked. Rebuild it with SETUP to start tracking." }
            default   { $vhdx }
        }
    } else {
        $ReleaseDot.Fill    = '#F03A47'
        $ReleaseStatus.Text = 'Not built'
        $tip                = "SETUP $label will build $vhdx"
    }
    # The dot carries the state; the path lives in a tooltip rather than on the
    # face of the window. The short label stays so the meaning doesn't rest on
    # colour alone (red/green is the worst pairing for colour-blind users).
    $ReleaseDot.ToolTip    = $tip
    $ReleaseStatus.ToolTip = $tip
    # The disk needed depends on whether this parent still has to be built.
    Update-HostStatus
}

# --- Host memory and disk ---------------------------------------------------
# Rough needs, from real builds: media ~6 GB + parent ~16 GB, and a new VM's
# differencing disk grows to ~10 GB once it has enrolled and updated.
$script:HostRamRecommendedGB = 16
$script:BuildDiskGB          = 30
$script:VmDiskGB             = 10

# Free memory is what Task Manager calls Available. Disk is the drive that
# holds the VMs and parents. A value that can't be read comes back $null.
function Get-HostResources {
    $r = [ordered]@{ TotalRamGB = $null; FreeRamGB = $null; Drive = $null; FreeDiskGB = $null }
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $r.TotalRamGB = [Math]::Round($os.TotalVisibleMemorySize / 1MB)
        $r.FreeRamGB  = [Math]::Floor($os.FreePhysicalMemory / 1MB)
    } catch { }
    try {
        $r.Drive      = [IO.Path]::GetPathRoot($VMPilotPaths.VMs).TrimEnd('\')
        $r.FreeDiskGB = [Math]::Floor((New-Object IO.DriveInfo $r.Drive).AvailableFreeSpace / 1GB)
    } catch { }
    [pscustomobject]$r
}

# Repaints from the last reading so dragging the RAM slider stays smooth;
# -Refresh (the 5-second timer, and after a run) reads the host again.
$script:HostRes = $null
function Update-HostStatus {
    param([switch]$Refresh)
    if ($Refresh -or -not $script:HostRes) { $script:HostRes = Get-HostResources }
    $h     = $script:HostRes
    $ramGB = [int]$RamSlider.Value
    $amber = '#E3B341'; $green = '#3FB950'

    if ($null -eq $h.FreeRamGB) {
        $RamDot.Fill = '#707070'; $RamStatus.Text = 'Memory: unknown'; $tip = 'Could not read host memory.'
    } elseif ($ramGB -gt $h.FreeRamGB) {
        $RamDot.Fill = $amber; $RamStatus.Text = "Memory: only $($h.FreeRamGB) GB free"
        $tip = "The VM is set to $ramGB GB but the host has $($h.FreeRamGB) GB free, so Hyper-V may refuse to start it. Close some apps or lower RAM."
    } elseif ($h.TotalRamGB -lt $script:HostRamRecommendedGB) {
        $RamDot.Fill = $amber; $RamStatus.Text = "Memory: $($h.FreeRamGB) of $($h.TotalRamGB) GB free"
        $tip = "This host has $($h.TotalRamGB) GB of RAM. VM-Pilot works best with $($script:HostRamRecommendedGB) GB or more: Windows needs room alongside a 4 GB VM, or both run slowly."
    } else {
        $RamDot.Fill = $green; $RamStatus.Text = "Memory: $($h.FreeRamGB) of $($h.TotalRamGB) GB free"
        $tip = "Room for a $ramGB GB VM."
    }
    $RamDot.ToolTip = $tip; $RamStatus.ToolTip = $tip

    $parentBuilt = Test-Path -LiteralPath (Get-ParentVhdxPath -Release (Get-SelectedRelease) -Language (Get-SelectedLanguage)) -PathType Leaf
    $need = if ($parentBuilt) { $script:VmDiskGB } else { $script:BuildDiskGB }
    if ($null -eq $h.FreeDiskGB) {
        $DiskDot.Fill = '#707070'; $DiskStatus.Text = 'Disk: unknown'; $tip = "Could not read free space for $($VMPilotPaths.VMs)."
    } else {
        $DiskStatus.Text = "Disk $($h.Drive) $($h.FreeDiskGB) GB free"
        $what = if ($parentBuilt) { 'A new VM' } else { 'Building this parent plus a VM' }
        if ($h.FreeDiskGB -lt $need) {
            $DiskDot.Fill = $amber
            $tip = "$what needs about $need GB on $($h.Drive) and only $($h.FreeDiskGB) GB is free. Free up space or remove old VMs with CLEANUP VMs."
        } else {
            $DiskDot.Fill = $green
            $tip = "$what needs about $need GB on $($h.Drive)."
        }
    }
    $DiskDot.ToolTip = $tip; $DiskStatus.ToolTip = $tip
}

# Asks before a run or build that the host probably can't finish. Returns
# $true to go ahead. -RamGB checks free memory; -DiskGB checks the VMs drive.
function Confirm-HostResources {
    param([int]$RamGB, [int]$DiskGB, [string]$Action, $Owner = $window)
    $h = Get-HostResources
    $issues = @()
    if ($RamGB -and $null -ne $h.FreeRamGB -and $RamGB -gt $h.FreeRamGB) {
        $issues += "The VM is set to $RamGB GB of RAM, but this host has only $($h.FreeRamGB) GB free. Hyper-V may refuse to start it."
    }
    if ($DiskGB -and $null -ne $h.FreeDiskGB -and $h.FreeDiskGB -lt $DiskGB) {
        $issues += "$Action needs about $DiskGB GB on $($h.Drive), but only $($h.FreeDiskGB) GB is free."
    }
    if (-not $issues) { return $true }
    $ans = Show-VMPilotDialog -Title 'Low on resources' -Owner $Owner -Width 520 `
               -Message (($issues -join "`n`n") + "`n`nContinue anyway?") `
               -PrimaryText 'CONTINUE ANYWAY' -SecondaryText 'CANCEL'
    $ans -eq 'Primary'
}

# "Get Windows 11 Install Media" wizard. The primary path is fully automatic:
# the builder resolves the selected release's media from Microsoft's Feature Update
# catalog (products.xml), downloads it, verifies its hash and applies
# it. USE EXISTING ISO is the escape hatch for anyone who already has media, or
# whose network blocks the download — it feeds the file straight to the builder
# via -IsoPath. Either way the builder auto-detects the release and names the
# VHDX C:\VMs\Win11-<release>.vhdx, exactly where the GUI looks for it. The
# build streams live progress into this window via a runspace + Dispatcher,
# mirroring Start-Workflow.
$script:WizRunspace  = $null
$script:WizPSInst    = $null
$script:WizApplyTimer = $null
$script:WizCloseTimer = $null
function Show-Win11IsoWizard {
    # Defaults to whatever WINDOWS RELEASE and LANGUAGE are selected in the
    # main window, so the SETUP button and the auto-triggered path always
    # build the same parent the user is about to deploy.
    param(
        [ValidateScript({ $VMPilotReleases.Contains($_) })][string]$Release = (Get-SelectedRelease),
        [string]$Language = (Get-SelectedLanguage)
    )

    $targetVhdx = Get-ParentVhdxPath -Release $Release -Language $Language
    # "Windows 11 26H2" / "Windows 10 22H2", plus the language as Microsoft
    # names it. Escaped because both land inside XAML attribute values.
    $osName   = "$($VMPilotReleases[$Release].OS) $($Release -replace '^Win10-', '')"
    $langItem = @($LanguageBox.Items) | Where-Object { $_.Tag -eq $Language } | Select-Object -First 1
    $langName = [Security.SecurityElement]::Escape($(if ($langItem) { [string]$langItem.Content } else { $Language }))
    $isWin10  = $VMPilotReleases[$Release].OS -eq 'Windows 10'
    $win10Visibility = if ($isWin10) { 'Visible' } else { 'Collapsed' }

    # Update mode: the parent exists and Microsoft lists a newer build. Same
    # build as always, worded as an update and naming both builds.
    $upd = if ((Test-Path -LiteralPath $targetVhdx) -and $script:Settings.CheckForUpdates) { Get-ParentUpdateState $targetVhdx } else { $null }
    $isUpdate = $upd -and $upd.State -eq 'UpdateAvailable'
    $verb       = if ($isUpdate) { 'Update' } else { 'Get' }
    $buildLabel = if ($isUpdate) { 'DOWNLOAD &amp; UPDATE' } else { 'DOWNLOAD &amp; BUILD' }
    $intro      = if ($isUpdate) { "Microsoft has newer $osName media in $langName ($($upd.Latest)) than this parent was built from ($($upd.Current)). Download it and rebuild the parent VHDX - hash-verified and applied for you, as before." }
                  else { "Download $osName in $langName straight from Microsoft and build the VM-Pilot parent VHDX from it. Nothing to click through - the media is resolved, downloaded, hash-verified and applied for you." }

    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$verb $osName Install Media" Width="560" SizeToContent="Height"
        WindowStartupLocation="CenterOwner"
        Background="#161616" Foreground="#FFFFFF"
        FontFamily="Segoe UI Variable, Segoe UI" ResizeMode="NoResize"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    $script:ThemeToken
  </Window.Resources>
  <Grid Margin="24">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <TextBlock Grid.Row="0" Text="$verb $osName Install Media" Style="{StaticResource DialogTitle}" FontSize="20"/>
    <StackPanel Grid.Row="1" Margin="0,8,0,18">
      <TextBlock Style="{StaticResource DialogMessage}" Text="$intro"/>
      <TextBlock Style="{StaticResource DialogMessage}" Visibility="$win10Visibility" Margin="0,10,0,0" Foreground="#E3B341"
                 Text="Windows 10 support ended in October 2025. This is the final 22H2 media (December 2023), so the VM starts unpatched - fine for capturing a hardware hash, but update it if you keep it."/>
    </StackPanel>

    <Border Grid.Row="2" Style="{StaticResource Card}" Margin="0,0,0,18">
      <StackPanel>
        <TextBlock Style="{StaticResource StepText}" Text="1.  Click $buildLabel below."/>
        <TextBlock Style="{StaticResource StepText}" Text="2.  VM-Pilot resolves the official $osName media in $langName from Microsoft's own media catalog and downloads it - roughly 4-6 GB, so allow 10-30 minutes on a typical connection."/>
        <TextBlock Style="{StaticResource StepText}" Text="3.  The download is checked against Microsoft's published size and hash, then applied to $targetVhdx with a live percentage."/>
        <TextBlock Style="{StaticResource StepText}" Margin="0" Text="Already have $osName media in ${langName}? Click USE EXISTING ISO instead and pick the file - that skips the download entirely."/>
      </StackPanel>
    </Border>

    <StackPanel Grid.Row="3" Margin="0,0,0,8">
      <!-- Maximum size of the parent VHDX; every VM built on it inherits it.
           The disk is dynamic, so it only takes up what Windows writes. -->
      <Grid>
        <TextBlock Text="DISK SIZE" Style="{StaticResource FieldLabel}"/>
        <TextBlock Text="{Binding Value, ElementName=DiskSlider, StringFormat='{}{0:0} GB'}" Style="{StaticResource FieldValue}"/>
      </Grid>
      <Slider x:Name="DiskSlider" Minimum="30" Maximum="50" Value="50" Style="{StaticResource ValueSlider}"/>
      <TextBlock Style="{StaticResource HintText}" Margin="0,2,0,16"
                 Text="The most each VM's disk can grow to. It only uses what Windows writes, about 20-25 GB."/>
      <StackPanel Orientation="Horizontal">
        <Button x:Name="BtnBuild" Content="$buildLabel" Width="200" Height="40"
                Style="{StaticResource SuccessButton}"/>
        <Button x:Name="BtnUseIso" Content="USE EXISTING ISO" Width="190" Height="40" Margin="10,0,0,0"
                Style="{StaticResource PrimaryButtonSmall}"/>
      </StackPanel>
    </StackPanel>

    <StackPanel Grid.Row="4" Margin="0,8,0,0">
      <TextBlock x:Name="WizStatus" Foreground="#C0C0C0" FontSize="12" TextWrapping="Wrap"
                 Visibility="Collapsed" Margin="0,0,0,8"/>
      <ProgressBar x:Name="WizBar" Height="4" IsIndeterminate="True"
                   Foreground="{StaticResource SuccessBrush}"
                   Visibility="Collapsed"/>
    </StackPanel>

    <Button Grid.Row="5" x:Name="BtnClose" Content="CLOSE" Width="100"
            HorizontalAlignment="Right" Margin="0,16,0,0"
            Style="{StaticResource SecondaryButton}"/>
  </Grid>
</Window>
"@
    $dlg = New-ThemedWindow -WindowXaml $x
    $dlg.Owner = $window

    $btnBuild  = $dlg.FindName('BtnBuild')
    $btnUseIso = $dlg.FindName('BtnUseIso')
    $btnClose  = $dlg.FindName('BtnClose')
    $wizStatus = $dlg.FindName('WizStatus')
    $wizBar    = $dlg.FindName('WizBar')
    $diskSlider = $dlg.FindName('DiskSlider')
    # The slider clamps a saved value outside 30-50.
    $n = 0
    if ([int]::TryParse("$($script:Settings.DiskGB)", [ref]$n)) { $diskSlider.Value = $n }

    # Guard: if this release's parent VHDX already exists, warn BEFORE anything
    # expensive — ahead of the multi-GB download on one path and ahead of the
    # file picker on the other. Rebuilding replaces it, and it's blocked
    # entirely while a VM depends on it, so catch that here instead of after a
    # doomed build. Best-effort; if Hyper-V queries fail we still warn about
    # the file existing. Returns $true when the caller should proceed.
    #
    # Scoped to $targetVhdx, not every Win11-*.vhdx: releases have separate
    # parents, so building 24H2 must not warn about an untouched 25H2 parent.
    function Confirm-WizardRebuild {
        $existing = @(Get-Item -LiteralPath $targetVhdx -ErrorAction SilentlyContinue)
        if ($existing.Count -eq 0) { return $true }

        $deps = @()
        try { $deps = @(Get-VMPilotDependentVMs -VhdxPath $targetVhdx | ForEach-Object Name | Select-Object -Unique) } catch { }

        $action = if ($isUpdate) { 'Updating' } else { 'Rebuilding' }
        $msg    = "$action replaces the $osName ($Language) parent VHDX that already exists."
        $detail = ($existing | ForEach-Object { $_.FullName }) -join "`r`n"
        if ($deps.Count) {
            # Their differencing disks only hold changes on top of this exact
            # file, so they can't survive it being replaced. VM-Pilot VMs are
            # throwaway, so offer to remove them here rather than sending the
            # user off to CLEANUP VMs.
            $msg   += " The VM(s) below were built on it and can't survive it being replaced. They'll be removed (VM and disk) before the build starts. Records in Intune / Autopilot / Entra aren't touched - use CLEANUP VMs first if you need those gone too."
            $detail += "`r`n`r`nVMs to remove:`r`n  " + ($deps -join "`r`n  ")
        }
        $verbWord = if ($isUpdate) { 'UPDATE' } else { 'REBUILD' }
        $primary  = if ($deps.Count) { "REMOVE VMs & $verbWord" } else { $verbWord }
        $ans = Show-VMPilotDialog -Title "$($VMPilotReleases[$Release].Label) parent VHDX already exists" -Message "$msg`r`n`r`nContinue?" `
            -Detail $detail -PrimaryText $primary -SecondaryText 'CANCEL' -Danger -Width 560 -Owner $dlg
        if ($ans -ne 'Primary') { return $false }

        foreach ($n in $deps) {
            $wizStatus.Visibility = 'Visible'; $wizStatus.Foreground = '#C0C0C0'
            $wizStatus.Text = "Removing VM $n…"
            # Let the status paint. The priority must be typed: a plain string
            # binds to the delegate's args and throws "Parameter count mismatch".
            $dlg.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
            Remove-VMPilotVM -Name $n
        }
        $left = @(Get-VMPilotDependentVMs -VhdxPath $targetVhdx)
        if ($left.Count) {
            $wizStatus.Foreground = '#F03A47'
            $wizStatus.Text = "Couldn't remove: $(($left.Name) -join ', '). Remove them with CLEANUP VMs, then try again."
            return $false
        }
        return $true
    }

    # Both buttons run the same build; they differ only in where the media
    # comes from. Empty $IsoPath means "let the builder download it".
    function Start-WizardBuild {
        param([string]$IsoPath = '')

        if (-not (Test-Path $script:BuilderScript)) {
            $wizStatus.Visibility = 'Visible'; $wizStatus.Foreground = '#F03A47'
            $wizStatus.Text = "Builder not found: $script:BuilderScript"
            return
        }

        # Lock the UI while building; a mid-build close would orphan the runspace.
        $btnBuild.IsEnabled  = $false; $btnBuild.Content = 'BUILDING…'
        $btnUseIso.IsEnabled = $false; $btnClose.IsEnabled = $false
        $diskSlider.IsEnabled = $false
        $sizeGB = [int]$diskSlider.Value
        $script:Settings.DiskGB = $sizeGB
        Save-VMPilotSettings $script:Settings
        $wizStatus.Visibility = 'Visible'; $wizStatus.Foreground = '#C0C0C0'
        $wizStatus.Text = if ($IsoPath) { 'Starting build…' } else { 'Preparing download…' }
        $wizBar.Visibility = 'Visible'; $wizBar.IsIndeterminate = $true

        $wizState = [hashtable]::Synchronized(@{ Applying = $false; Succeeded = $false })

        # Auto-close after a successful build, driven from THIS (UI) thread.
        # The runspace can't close the dialog itself: in PowerShell 7 a
        # scriptblock delegate runs back on the runspace that created it, so
        # Dispatcher.BeginInvoke({ $Window.Close() }) from the build ended up
        # calling Close() off the UI thread ("The calling thread cannot access
        # this object...") and left the finished wizard stuck open. The build
        # just raises Succeeded; this timer sees it and closes after a pause
        # long enough to read the success message.
        # GetNewClosure: this function returns long before the timer fires, so
        # the handler has to carry its own copies of these locals. It only
        # copies THIS scope's variables, hence the local alias for $dlg.
        if ($script:WizCloseTimer) { $script:WizCloseTimer.Stop() }   # from a failed earlier attempt
        $wizDlg     = $dlg
        $closeTimer = New-Object System.Windows.Threading.DispatcherTimer
        $closeTimer.Interval = [TimeSpan]::FromMilliseconds(250)
        $closeClock = [System.Diagnostics.Stopwatch]::new()
        $closeTimer.Add_Tick({
            if (-not $wizState.Succeeded) { return }
            if (-not $closeClock.IsRunning) { $closeClock.Start(); return }
            if ($closeClock.ElapsedMilliseconds -ge 2200) {
                $closeTimer.Stop()
                $wizDlg.Close()
            }
        }.GetNewClosure())
        $script:WizCloseTimer = $closeTimer
        $closeTimer.Start()

        $shared = @{
            Window        = $dlg
            Status        = $wizStatus
            Bar           = $wizBar
            BuildBtn      = $btnBuild
            UseIsoBtn     = $btnUseIso
            CloseBtn      = $btnClose
            DiskSlider    = $diskSlider
            SizeGB        = $sizeGB
            BuilderScript = $script:BuilderScript
            IsoPath       = $IsoPath
            Release       = $Release
            Language      = $Language
            WizState      = $wizState
        }

        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
        foreach ($k in $shared.Keys) { $rs.SessionStateProxy.SetVariable($k, $shared[$k]) }
        $ps = [powershell]::Create(); $ps.Runspace = $rs
        $script:WizRunspace = $rs; $script:WizPSInst = $ps

        # Drive the apply percentage from a UI-thread timer. Expand-WindowsImage
        # reports progress through DISM's native callback, which does NOT land on
        # the runspace progress stream, so we can't read a % from the cmdlet.
        # Instead, once the builder announces its "Apply target: <drive> <bytes>",
        # poll that volume's used space against the total apply size every 1.5s
        # while Applying is true. Runs on the UI thread, so it touches $wizBar /
        # $wizStatus directly (no Dispatcher marshalling needed).

        $build = {
            function WSet { param([string]$t, [string]$c = '#C0C0C0')
                $Window.Dispatcher.Invoke([Action]{ $Status.Text = $t; $Status.Foreground = $c }) }
            function WBar { param([int]$p = -1)
                $Window.Dispatcher.Invoke([Action]{
                    if ($p -lt 0) { $Bar.IsIndeterminate = $true }
                    else { $Bar.IsIndeterminate = $false; $Bar.Maximum = 100; $Bar.Value = $p }
                }) }
            function WDone { param([bool]$ok, [string]$msg)
                $Window.Dispatcher.Invoke([Action]{
                    $Bar.Visibility = 'Collapsed'
                    $Status.Text = $msg
                    $Status.Foreground = $(if ($ok) { '#3FB950' } else { '#F03A47' })
                    # CLOSE comes back either way. On failure so the error can be
                    # dismissed; on success so the user is never stranded when the
                    # auto-close below doesn't fire — which left the finished
                    # wizard stuck open with every button greyed out.
                    $CloseBtn.IsEnabled = $true
                    if (-not $ok) {
                        # Failure: keep the wizard open so the user can read the
                        # error and retry the build.
                        $UseIsoBtn.IsEnabled = $true
                        $DiskSlider.IsEnabled = $true
                        $BuildBtn.Content    = 'DOWNLOAD & BUILD'
                        $BuildBtn.IsEnabled  = $true
                    }
                }) }

            $script:builtPath = $null
            try {
                # No -OutVhdx → the builder auto-detects the release and
                # language and names the VHDX with Get-VMPilotParentVhdxName,
                # the same helper Get-ParentVhdxPath uses.
                #
                # -IsoPath only when the user picked their own media on the UI
                # thread; omitting it puts the builder on its download path.
                #
                # *>&1 (NOT 2>&1): the builder reports every phase via
                # Write-Host, which lands on the information stream. Inside a
                # runspace 2>&1 captures only errors, so the phase lines would
                # never reach this parser and the bar would sit frozen. *>&1
                # merges all streams so the status updates actually flow.
                # -Release is always passed explicitly: it picks which media to
                # download, and on the supplied-media path it makes the builder
                # reject an image from the wrong release rather than quietly
                # writing a VHDX the GUI won't look for. -OSLanguage likewise.
                $builderArgs = @{ Release = $Release; OSLanguage = $Language; SizeGB = $SizeGB }
                if ($IsoPath) { $builderArgs['IsoPath'] = $IsoPath }

                & $BuilderScript @builderArgs *>&1 | ForEach-Object {
                    $line = "$_"
                    if     ($line -match '^Updating media catalog')            { WSet 'Checking Microsoft for the latest media catalog…'; WBar -1 }
                    elseif ($line -match '^Resolving ')                        { WSet 'Resolving media from Microsoft…'; WBar -1 }
                    elseif ($line -match '^Catalog match: (.+)$')              { WSet "Found: $($Matches[1].Trim())" }
                    elseif ($line -match 'Verifying cached media')             { WSet 'Verifying cached media…'; WBar -1 }
                    elseif ($line -match '^Reusing cached media')              { WSet 'Reusing cached media.'; WBar -1 }
                    elseif ($line -match '^Downloading media')                 { WSet 'Downloading Windows media…'; WBar 0 }
                    elseif ($line -match '^Download progress: (\d+)% \((\d+) / (\d+) MB\)') {
                                                                                 $pct = [int]$Matches[1]
                                                                                 WBar $pct
                                                                                 WSet "Downloading… $pct%  ($($Matches[2]) / $($Matches[3]) MB)" }
                    elseif ($line -match '^Download progress: unknown \((\d+) MB') {
                                                                                 WBar -1
                                                                                 WSet "Downloading… $($Matches[1]) MB (total size not reported yet)" }
                    elseif ($line -match '^Download progress: (\d+)')          { $pct = [int]$Matches[1]; WBar $pct; WSet "Downloading… $pct%" }
                    elseif ($line -match '^Download size verified')            { WSet 'Download complete.' }
                    elseif ($line -match '^Verifying (SHA256|SHA1)')           { WSet "Verifying download ($($Matches[1]))…"; WBar -1 }
                    elseif ($line -match '^(SHA256|SHA1) verified')            { WSet 'Download verified.' }
                    elseif ($line -match 'published no hash for this media')   { WSet 'Downloaded (no catalog hash to verify against).'; WBar -1 }
                    elseif ($line -match 'Using supplied ISO')                 { WSet 'Using supplied ISO…'; WBar -1 }
                    elseif ($line -match 'Using downloaded image directly')    { WSet 'Reading downloaded image…'; WBar -1 }
                    elseif ($line -match 'Mounting ISO')                       { WSet 'Mounting ISO…'; WBar -1 }
                    elseif ($line -match '^Detected (.+) in image')            { WSet "Detected $($Matches[1]) - building..." }
                    elseif ($line -match 'Output VHDX name set from image: (.+)$') { $script:builtPath = $Matches[1].Trim(); WSet "Target: $script:builtPath" }
                    elseif ($line -match 'Using image index')                  { WSet 'Reading install image…' }
                    elseif ($line -match 'Creating .*GB, dynamic')             { WSet 'Creating empty VHDX…'; WBar -1 }
                    elseif ($line -match 'Applying image')                     { WSet 'Applying Windows image…'; WBar -1; $WizState.Applying = $true }
                    elseif ($line -match '^Apply progress: (\d+)')             { $pct = [int]$Matches[1]; WBar $pct; WSet "Applying Windows image… $pct%" }
                    elseif ($line -match 'DISM apply verified')                { $WizState.Applying = $false; WSet 'DISM apply verified.'; WBar -1 }
                    elseif ($line -match 'Writing UEFI')                       { WSet 'Writing UEFI boot files…' }
                    elseif ($line -match 'Boot files verified')               { WSet 'UEFI boot files verified.' }
                    elseif ($line -match 'Dismounting')                       { WSet 'Finalizing VHDX…' }
                    elseif ($line -match '^Done: (.+)$')                       { $script:builtPath = $Matches[1].Trim() }
                }
                if ($script:builtPath -and (Test-Path $script:builtPath)) {
                    WDone $true "Parent VHDX built. Build your first VM!"
                } else {
                    WDone $true 'Build your first VM!'
                }
                # The UI-thread close timer takes it from here.
                $WizState.Succeeded = $true
            } catch {
                WDone $false "Build failed: $($_.Exception.Message)"
            }
        }
        [void]$ps.AddScript($build)
        [void]$ps.BeginInvoke()
    }

    # Automatic path: builder resolves + downloads the media itself.
    $btnBuild.Add_Click({
        if (-not (Confirm-HostResources -DiskGB $script:BuildDiskGB -Action 'Building a parent' -Owner $dlg)) { return }
        if (-not (Confirm-WizardRebuild)) { return }
        Start-WizardBuild
    })

    # Bring-your-own-media path. The picker runs here on the UI thread (owned
    # by this window) rather than inside the runspace, so it can't pop up
    # behind the wizard.
    $btnUseIso.Add_Click({
        if (-not (Confirm-HostResources -DiskGB $script:BuildDiskGB -Action 'Building a parent' -Owner $dlg)) { return }
        if (-not (Confirm-WizardRebuild)) { return }
        $ofd = New-Object Microsoft.Win32.OpenFileDialog
        $ofd.Filter      = 'Windows install media (*.iso;*.esd;*.wim)|*.iso;*.esd;*.wim|All files (*.*)|*.*'
        $ofd.Title       = "Select your $osName ($Language) install media"
        $ofd.Multiselect = $false
        if (-not $ofd.ShowDialog($dlg)) { return }
        Start-WizardBuild -IsoPath $ofd.FileName
    })

    $btnClose.Add_Click({ $dlg.Close() })
    $dlg.Add_Closing({
        if ($script:WizCloseTimer) { $script:WizCloseTimer.Stop(); $script:WizCloseTimer = $null }
        $psInst = $script:WizPSInst; $wizRs = $script:WizRunspace
        if ($psInst -and $psInst.InvocationStateInfo.State -eq 'Running') {
            # Closed mid-build (title-bar X). A synchronous Stop() here can
            # deadlock: the build may be blocked in Dispatcher.Invoke waiting
            # for this very thread. Stop asynchronously and dispose once the
            # pipeline has actually stopped.
            try { [void]$psInst.BeginStop({ try { $psInst.Dispose(); $wizRs.Dispose() } catch { } }.GetNewClosure(), $null) } catch { }
        } else {
            # Finished (or never started): nothing is running, so dispose now.
            if ($psInst) { try { $psInst.Dispose() } catch { } }
            if ($wizRs)  { try { $wizRs.Dispose() } catch { } }
        }
        $script:WizPSInst = $null; $script:WizRunspace = $null
    })

    [void]$dlg.ShowDialog()
}

# --- Workflow runspace ----------------------------------------------------
$script:Runspace = $null
$script:PSInst   = $null
$script:RunTimer = $null

function Start-Workflow {
    $vmName   = $VMNameBox.Text.Trim()
    $cpu      = [int]$CpuSlider.Value
    $ramGB    = [int]$RamSlider.Value
    $online   = [bool]$ModeOnline.IsChecked
    # Offline only: v2 collects the device identifier instead of the hash, and
    # ignores the group tag (device preparation has no per-device tag).
    $collectId = (-not $online) -and [bool]$ApV2.IsChecked
    $groupTag  = if ($collectId) { '' } else { "$($GroupTagBox.Text)".Trim() }
    if ($groupTag -and -not $online) { Add-RecentGroupTag -Tag $groupTag }
    # Each release + language gets its own parent VHDX, so they all coexist
    # and switching between them never rebuilds another one.
    $release    = Get-SelectedRelease
    $language   = Get-SelectedLanguage
    $bootSource = Get-ParentVhdxPath -Release $release -Language $language

    if ([string]::IsNullOrWhiteSpace($vmName)) {
        Set-Result -Text 'VM name cannot be empty.' -Color '#F03A47'
        return
    }

    # Network: the switch picked in Settings, else Default Switch, else the
    # first External one. Checked before any parent build, so a run never
    # gets 20 minutes in only to stop here.
    $switches = @(); try { $switches = @(Get-VMPilotSwitches) } catch { }
    $vmSwitch = Resolve-VMPilotSwitch -Preferred $script:Settings.Switch -Switches $switches
    if (-not $vmSwitch) {
        Set-Result -Text 'No network switch can reach the internet. Choose or create one in Settings (the gear, top right).' -Color '#F03A47'
        return
    }

    # If no cached parent VHDX exists yet, send the user through the guided
    # "Get Windows 11 Install Media" wizard (download the ISO from Microsoft's
    # official page, then build the VHDX from it). The wizard is modal and
    # self-contained; it names the VHDX C:\VMs\Win11-<release>.vhdx. When it
    # returns, re-check — if the VHDX still isn't there the user cancelled or
    # the build failed, so bail before spawning the VM-creation runspace.
    if (-not (Test-Path $bootSource -PathType Leaf)) {
        Set-Status -Text "No $($VMPilotReleases[$release].Label) ($language) parent VHDX yet — opening the install-media wizard…"
        Show-Win11IsoWizard -Release $release -Language $language
        Update-ReleaseStatus
        if (-not (Test-Path $bootSource -PathType Leaf)) {
            Set-Status -Text 'Parent VHDX not built — cancelled.'
            return
        }
    }

    # After the wizard: the parent exists now, so only the VM's needs count.
    if (-not (Confirm-HostResources -RamGB $ramGB -DiskGB $script:VmDiskGB -Action 'A new VM')) {
        Set-Status -Text 'Cancelled — not enough free memory or disk.'
        return
    }

    Hide-CompletedIcon
    $window.Dispatcher.Invoke([Action]{ $ResultText.Visibility = 'Collapsed'; $ResultText.Text = '' })
    $script:RunResult = [hashtable]::Synchronized(@{ Identifier = $collectId })
    Set-Status -Text 'Starting…'
    $RunButton.IsEnabled    = $false
    $RunButton.Content      = 'WORKING…'
    $ActivityBar.Visibility = 'Visible'

    # Online mode: VM lands at OOBE region screen (no unattend). We inject a single
    # C:\import.bat into the VHDX. User does SHIFT+F10 in vmconnect and runs it:
    # the bat installs Get-WindowsAutopilotImportGUICommunity from PSGallery and
    # launches it. That GUI picks v1 (hash) or v2 (identifier), collects Group Tag /
    # Assigned User, handles Connect-MgGraph (browser sign-in), the upload, the
    # assignment poll, and the reboot which returns the VM to OOBE → AutoPilot
    # self-enrolls. Device never leaves OOBE state.

    $sharedVars = @{
        VMName              = $vmName
        CpuCount            = $cpu
        RamGB               = $ramGB
        SwitchName          = $vmSwitch.Name
        Online              = $online
        CollectIdentifier   = $collectId
        GroupTag            = $groupTag
        Release             = $release
        ScriptDir           = $PSScriptRoot
        VMTag               = $VMPilotVMTag      # marks the VM as VM-Pilot's (Notes)
        BootSource      = $bootSource            # per-release override
        BuilderScript   = $script:BuilderScript
        VMPath          = $script:VMPath
        FilesToCopy     = $script:FilesToCopy
        SearchPattern   = $script:SearchPattern
        SearchPatternV2 = $script:SearchPatternV2
        SourceFolder    = $script:SourceFolder
        DestinationPath = Get-VMPilotExportFolder -Settings $script:Settings
        RunResult       = $script:RunResult      # workflow -> UI thread: CsvPath once collected
        ImportScriptName     = $script:ImportScriptName
        ImportBatInVM        = $script:ImportBatInVM
        CollectScriptInVM    = $script:CollectScriptInVM
        Window          = $window
        StatusText      = $StatusText
        ResultText      = $ResultText
        CompletedIcon   = $CompletedIcon
        SerialPanel     = $SerialPanel
        SerialText      = $SerialText
        RunButton       = $RunButton
        ActivityBar     = $ActivityBar
        ModeOnline      = $ModeOnline
        ApV2            = $ApV2
    }

    $script:Runspace = [runspacefactory]::CreateRunspace()
    $script:Runspace.ApartmentState = 'STA'
    $script:Runspace.ThreadOptions  = 'ReuseThread'
    $script:Runspace.Open()
    foreach ($k in $sharedVars.Keys) {
        $script:Runspace.SessionStateProxy.SetVariable($k, $sharedVars[$k])
    }

    $script:PSInst = [powershell]::Create()
    $script:PSInst.Runspace = $script:Runspace

    $workflow = {
        function Set-Status {
            param([string]$Text)
            $Window.Dispatcher.Invoke([Action]{ $StatusText.Text = $Text })
        }
        function Set-Result {
            param([string]$Text, [string]$Color = '#F03A47')
            $Window.Dispatcher.Invoke([Action]{
                $CompletedIcon.Visibility = 'Collapsed'
                $ResultText.Text          = $Text
                $ResultText.Foreground    = $Color
                $ResultText.Visibility    = 'Visible'
            })
        }
        function Set-Done {
            $Window.Dispatcher.Invoke([Action]{
                $StatusText.Text          = ''
                $ResultText.Text          = ''
                $ResultText.Visibility    = 'Collapsed'
                $CompletedIcon.Visibility = 'Visible'
            })
        }
        function Show-Serial {
            param([string]$Value)
            if ([string]::IsNullOrWhiteSpace($Value)) { return }
            $Window.Dispatcher.Invoke([Action]{
                $SerialText.Text         = $Value
                $SerialPanel.Visibility  = 'Visible'
                try { [System.Windows.Clipboard]::SetText($Value) } catch { }
            })
        }
        function Restore-Button {
            $Window.Dispatcher.Invoke([Action]{
                $RunButton.IsEnabled = $true
                if ($ModeOnline.IsChecked)  { $RunButton.Content = 'CREATE VM' }
                elseif ($ApV2.IsChecked)    { $RunButton.Content = 'CREATE VM & COLLECT IDENTIFIER' }
                else                        { $RunButton.Content = 'CREATE VM & COLLECT HWID' }
                $ActivityBar.Visibility = 'Collapsed'
                $StatusText.Text = ''
            })
        }

        # Switch the progress bar between indeterminate and determinate.
        function Set-Progress {
            param([int]$Percent = -1)
            $Window.Dispatcher.Invoke([Action]{
                if ($Percent -lt 0) {
                    $ActivityBar.IsIndeterminate = $true
                } else {
                    $ActivityBar.IsIndeterminate = $false
                    $ActivityBar.Maximum         = 100
                    $ActivityBar.Value           = $Percent
                }
            })
        }



        try {
            # ===== VHDX template =====
            # The parent VHDX is built up-front via the "Get Windows 11 Install
            # Media" wizard (Show-Win11IsoWizard) on the UI thread before this
            # runspace spawns, so by now it must exist. Guard defensively.
            if (-not (Test-Path $BootSource -PathType Leaf)) {
                Set-Result -Text "Parent VHDX not found: $BootSource. Build it first via SETUP." -Color '#F03A47'
                Restore-Button
                return
            }
            Set-Status 'VHDX template ready (cached)'

            # ===== Create VM =====
            # Free any lingering handles on the parent VHDX before creating a
            # differencing-disk child. wimserv.exe (Windows Imaging Service)
            # commonly holds the parent open after DISM-apply finishes, which
            # makes the New-VM differencing-disk creation fail with
            # 0x80070020 "The process cannot access the file because it is
            # being used by another process".
            $stuck = Get-Process wimserv, wimlib-imagex, dism -ErrorAction SilentlyContinue
            if ($stuck) {
                Set-Status 'Releasing parent VHDX (closing wimserv handles)…'
                $stuck | Stop-Process -Force -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 2
            }

            Set-Status 'Creating virtual machine…'
            if (Get-VM -Name $VMName -ErrorAction SilentlyContinue) {
                Set-Result -Text "A VM named '$VMName' already exists. Pick a different name." -Color '#F03A47'
                Restore-Button
                return
            }
            if (-not (Test-Path $VMPath)) { New-Item -Path $VMPath -ItemType Directory -Force | Out-Null }

            # Chosen on the UI thread (Resolve-VMPilotSwitch); it could only
            # be missing if someone deleted it in the last few seconds.
            $sw = Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $sw) {
                Set-Result -Text "Network switch '$SwitchName' no longer exists. Choose another in Settings." -Color '#F03A47'
                Restore-Button
                return
            }

            # Gen 2 / Secure Boot / vTPM VM on a differencing disk over the
            # parent VHDX. Ported from HyperV.VMFactory's New-HyperVVM local
            # path (Sascha Stumpler, MIT -- see LICENSE) with the defaults
            # VM-Pilot always used, so no module has to be installed.
            $vmDiskDir = Join-Path $VMPath "$VMName\Virtual Hard Disks"
            $vmOSDisk  = Join-Path $vmDiskDir "${VMName}_C.vhdx"
            $vm = $null
            $diskCreated = $false
            try {
                $vm = New-VM -Name $VMName -Path $VMPath -Generation 2 -NoVHD `
                             -MemoryStartupBytes ([int64]$RamGB * 1GB) -ErrorAction Stop
                Connect-VMNetworkAdapter -VMName $VMName -SwitchName $sw.Name -ErrorAction Stop

                New-VHD -Path $vmOSDisk -ParentPath $BootSource -Differencing -ErrorAction Stop | Out-Null
                $diskCreated = $true
                Add-VMHardDiskDrive -VMName $VMName -ControllerType SCSI -Path $vmOSDisk -ErrorAction Stop
                # Disk first: a Gen 2 VM left on Network boot hangs on
                # "Start PXE over IPv4" until the PXE attempt times out.
                Set-VMFirmware -VMName $VMName -FirstBootDevice (Get-VMHardDiskDrive -VMName $VMName) -ErrorAction Stop

                # The Notes tag is how Reset VM-Pilot recognises its own VMs.
                Set-VM -VMName $VMName -ProcessorCount $CpuCount -AutomaticCheckpointsEnabled $false `
                       -AutomaticStartAction Nothing -AutomaticStopAction ShutDown `
                       -Notes "$VMTag ($([IO.Path]::GetFileName($BootSource)), $((Get-Date).ToString('yyyy-MM-dd')))" -ErrorAction Stop
                # Dynamic memory, but bounded: New-VM leaves it on with a
                # 0.5 GB floor and a 1 TB ceiling. Never past the RAM slider,
                # and never under 2 GB so Windows isn't starved while idle.
                Set-VMMemory -VMName $VMName -DynamicMemoryEnabled $true -MinimumBytes 2GB `
                             -StartupBytes ([int64]$RamGB * 1GB) -MaximumBytes ([int64]$RamGB * 1GB) -ErrorAction Stop
                Set-VMVideo -VMName $VMName -ResolutionType Single -HorizontalResolution 1920 -VerticalResolution 1080 -ErrorAction Stop
                Enable-VMIntegrationService -VMName $VMName -Name 'Guest Service Interface' -ErrorAction Stop
                Set-VMProcessor -VMName $VMName -ExposeVirtualizationExtensions $true -ErrorAction Stop
                # Windows 11 requires a TPM; the local key protector is what
                # lets Hyper-V enable the vTPM without a Guarded Fabric.
                Set-VMKeyProtector -VMName $VMName -NewLocalKeyProtector -ErrorAction Stop
                Enable-VMTPM -VMName $VMName -ErrorAction Stop
            } catch {
                # Don't leave a half-built VM behind: it would block a retry
                # under the same name and pin the parent VHDX. Only undo what
                # this run created -- never a pre-existing file at that path.
                $createError = $_
                if ($vm) { Remove-VM -VM $vm -Force -ErrorAction SilentlyContinue }
                if ($diskCreated) { Remove-Item -LiteralPath $vmOSDisk -Force -ErrorAction SilentlyContinue }
                throw "Creating VM '$VMName' failed: $($createError.Exception.Message)"
            }

            # ===== Inject mode-specific payload into the child VHDX =====
            # Online: single C:\import.bat (VM stays at OOBE; user runs it via Shift+F10)
            # Offline: collection bat + SetupComplete.cmd (VM auto-collects and shuts down)
            $childVhd = (Get-VMHardDiskDrive -VMName $VMName | Select-Object -First 1).Path

            if ($Online) {
                Set-Status 'Injecting AutoPilot import launcher into VM…'
            } else {
                Set-Status 'Injecting offline collection script into VM…'
                $collectSrc = Join-Path $ScriptDir $CollectScriptInVM
                if (-not (Test-Path $collectSrc -PathType Leaf)) {
                    Set-Result -Text "Collection script not found in repo at $collectSrc"
                    Restore-Button
                    return
                }
            }

            $mountFolder = Join-Path $env:TEMP "VMPilot-Inject-$(Get-Random)"
            New-Item -Path $mountFolder -ItemType Directory -Force | Out-Null
            # Disable Windows's global automount before Mount-VHD. The child
            # VHDX inherits the parent's multi-partition layout, and even
            # with -NoDriveLetter, Windows's automount service auto-assigns
            # letters to partitions it can read — including MSR partitions
            # with no filesystem, which trigger the "format disk in drive X:"
            # popup. mountvol /N suppresses automount globally; we restore
            # with /E in the finally block.
            & mountvol /N | Out-Null
            Mount-VHD -Path $childVhd -NoDriveLetter -ErrorAction Stop
            $partition = $null
            try {
                $vhdFile = Split-Path $childVhd -Leaf
                $disk = Get-Disk | Where-Object { $_.Location -like "*$vhdFile*" }
                $partition = $disk | Get-Partition | Sort-Object Size -Descending | Select-Object -First 1
                Add-PartitionAccessPath -InputObject $partition -AccessPath $mountFolder -ErrorAction Stop
                Start-Sleep -Seconds 1

                if ($Online) {
                    # Drop ONE entry point at C:\import.bat on the VHDX. The user runs it
                    # from the OOBE Shift+F10 prompt; it primes NuGet + trusts PSGallery so
                    # Install-Script never prompts, installs the single-file
                    # Get-WindowsAutopilotImportGUICommunity script, and launches it. That
                    # GUI covers both AutoPilot v1 (hardware hash + Group Tag / Assigned
                    # User + profile-assignment poll + reboot into enrollment) and v2
                    # (Device preparation identifier), so nothing else needs injecting.
                    #
                    # NOTE: `|` is literal inside cmd "..." — do NOT escape with ^|, that
                    # gets passed to PowerShell verbatim and fails to parse.
                    $batContent = @"
@echo off
title VM-Pilot AutoPilot Import
echo.
echo   VM-Pilot - AutoPilot Import
echo   Installing $ImportScriptName from the PowerShell Gallery...
echo   First run only - the VM needs internet access for this step.
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Confirm:`$false | Out-Null; Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue; if (-not (Get-InstalledScript -Name '$ImportScriptName' -ErrorAction SilentlyContinue)) { Install-Script -Name '$ImportScriptName' -Force -Scope AllUsers -Confirm:`$false }; `$s = Get-InstalledScript -Name '$ImportScriptName' -ErrorAction SilentlyContinue; if (-not `$s) { Write-Host '  Could not install $ImportScriptName - check the VM has internet access.' -ForegroundColor Red; Read-Host '  Press Enter to close'; exit 1 }; & (Join-Path `$s.InstalledLocation '$ImportScriptName.ps1')"
"@
                    [IO.File]::WriteAllText((Join-Path $mountFolder $ImportBatInVM), $batContent, [Text.UTF8Encoding]::new($false))
                } else {
                    # Offline: copy the collection script + generate SetupComplete.cmd that
                    # invokes it with -GroupTag (omitted if blank). Collection script writes
                    # the CSV with a 'Group Tag' column only when the value is non-empty.
                    $collectSrc = Join-Path $ScriptDir $CollectScriptInVM
                    Copy-Item -Path $collectSrc -Destination (Join-Path $mountFolder $CollectScriptInVM) -Force

                    # v2 writes a headerless Manufacturer,Model,Serial line instead of the
                    # hash CSV; -GroupTag doesn't apply there and is already blanked out.
                    $idArg  = if ($CollectIdentifier) { ' -Identifier' } else { '' }
                    $tagArg = if (-not [string]::IsNullOrWhiteSpace($GroupTag)) { " -GroupTag `"$GroupTag`"" } else { '' }
                    $setupContent = @"
@echo off
if not exist "C:\HWID" mkdir "C:\HWID"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\$CollectScriptInVM$idArg$tagArg > C:\HWID\collection.log 2>&1
shutdown /s /f /t 5
"@
                    $setupDir = Join-Path $mountFolder 'Windows\Setup\Scripts'
                    if (-not (Test-Path $setupDir)) { New-Item -Path $setupDir -ItemType Directory -Force | Out-Null }
                    [IO.File]::WriteAllText((Join-Path $setupDir 'SetupComplete.cmd'), $setupContent, [Text.UTF8Encoding]::new($false))
                }
            } finally {
                if ($partition) { Remove-PartitionAccessPath -InputObject $partition -AccessPath $mountFolder -ErrorAction SilentlyContinue }
                Dismount-VHD -Path $childVhd -ErrorAction SilentlyContinue
                Remove-Item $mountFolder -Force -Recurse -ErrorAction SilentlyContinue
                & mountvol /E | Out-Null  # restore Windows automount
            }

            # ===== Boot the VM and open vmconnect =====
            Set-Status 'Booting VM…'
            Start-VM -Name $VMName -ErrorAction Stop
            try { Start-Process vmconnect.exe -ArgumentList 'localhost', $VMName -ErrorAction Stop } catch { }

            # ===== Online mode: VM is at OOBE — user runs the community script via Shift+F10 =====
            # Community script handles upload + assignment + reboot-from-OOBE → AutoPilot enrolls.
            if ($Online) {
                # Query the VM's BIOS serial from Hyper-V settings so we can show it
                # in the GUI + clipboard (matches what Win32_BIOS will return inside the VM)
                try {
                    $ms = Get-CimInstance -Namespace 'root\virtualization\v2' `
                                          -ClassName 'Msvm_VirtualSystemSettingData' `
                                          -Filter "ElementName='$VMName' AND VirtualSystemType='Microsoft:Hyper-V:System:Realized'" `
                                          -ErrorAction SilentlyContinue
                    $bios = "$($ms.BIOSSerialNumber)"
                    if ($bios) { Show-Serial -Value $bios }
                } catch { }
                Set-Done
                Restore-Button
                return
            }

            $collectLabel = if ($CollectIdentifier) { 'device identifier' } else { 'hardware hash' }
            Set-Status "Collecting $collectLabel inside VM…"
            $maxWait = 900; $elapsed = 0; $shutdown = $false
            while ($elapsed -lt $maxWait) {
                $state = (Get-VM -Name $VMName -ErrorAction SilentlyContinue).State
                if ($state -eq 'Off') { $shutdown = $true; break }
                Start-Sleep -Seconds 5
                $elapsed += 5
                if ($elapsed % 30 -eq 0) {
                    Set-Status "Collecting $collectLabel inside VM… (${elapsed}s)"
                }
            }
            if (-not $shutdown) {
                Stop-VM -Name $VMName -TurnOff -Force -ErrorAction SilentlyContinue
            }

            # ===== Offline-only: wait for VM to self-shutdown, extract CSV, restart =====
            Set-Status 'Extracting CSV from VM…'
            $vhdPath = (Get-VM -Name $VMName).HardDrives | Select-Object -First 1 -ExpandProperty Path
            if ((Get-VM -Name $VMName).State -eq 'Running') {
                Stop-VM -Name $VMName -Force
                $t = 0; while ((Get-VM -Name $VMName).State -ne 'Off' -and $t -lt 60) { Start-Sleep -Seconds 1; $t++ }
                Start-Sleep -Seconds 3
            }

            $mountFolder = Join-Path $env:TEMP "VMPilot-Extract-$(Get-Random)"
            New-Item -Path $mountFolder -ItemType Directory -Force | Out-Null
            # Same automount suppression as the inject step — see comment there
            & mountvol /N | Out-Null
            Mount-VHD -Path $vhdPath -ReadOnly -NoDriveLetter -ErrorAction Stop
            $partition = $null
            $collected = $false
            try {
                $vhdFile = Split-Path $vhdPath -Leaf
                $disk = Get-Disk | Where-Object { $_.Location -like "*$vhdFile*" }
                # Largest partition is the OS volume (same rule as the inject step);
                # a fixed size floor breaks once the parent disk is 50 GB or smaller.
                $partition = $disk | Get-Partition | Sort-Object Size -Descending | Select-Object -First 1
                if (-not $partition) { throw "Could not find the OS partition on $vhdFile." }
                Add-PartitionAccessPath -InputObject $partition -AccessPath $mountFolder -ErrorAction Stop
                Start-Sleep -Seconds 1

                $sourcePath = $mountFolder
                $searchPath = Join-Path $sourcePath $SourceFolder
                if (Test-Path $searchPath) { $sourcePath = $searchPath }
                $pattern = if ($CollectIdentifier) { $SearchPatternV2 } else { $SearchPattern }
                $files = Get-ChildItem -Path $sourcePath -Filter $pattern -Recurse -File -ErrorAction SilentlyContinue |
                         Sort-Object LastWriteTime -Descending

                if ($files.Count -gt 0) {
                    if (-not (Test-Path $DestinationPath)) { New-Item -Path $DestinationPath -ItemType Directory -Force | Out-Null }
                    $destCsv = Join-Path $DestinationPath $files[0].Name
                    Copy-Item -Path $files[0].FullName -Destination $destCsv -Force
                    $collected = $true
                    # Read serial from the CSV so we can surface it in the GUI + clipboard.
                    # The v2 file is headerless (Intune's import format), so supply the
                    # column names rather than letting Import-Csv eat the only data row.
                    try {
                        if ($CollectIdentifier) {
                            $row = Import-Csv -Path $destCsv -Header 'Manufacturer','Model','Serial' | Select-Object -First 1
                            if ($row) { $script:CollectedSerial = "$($row.Serial)" }
                        } else {
                            $row = Import-Csv -Path $destCsv | Select-Object -First 1
                            if ($row) { $script:CollectedSerial = "$($row.'Device Serial Number')" }
                        }
                    } catch { }
                }
            } finally {
                if ($partition) { Remove-PartitionAccessPath -InputObject $partition -AccessPath $mountFolder -ErrorAction SilentlyContinue }
                Dismount-VHD -Path $vhdPath -ErrorAction SilentlyContinue
                Remove-Item $mountFolder -Force -Recurse -ErrorAction SilentlyContinue
                & mountvol /E | Out-Null  # restore Windows automount
            }

            Start-VM -Name $VMName -ErrorAction SilentlyContinue

            if ($collected) {
                if ($script:CollectedSerial) { Show-Serial -Value $script:CollectedSerial }
                # The UI thread's run timer sees this once the workflow ends and
                # pops Show-CollectedDialog; that dialog lives in the main runspace.
                $RunResult.CsvPath = $destCsv
                Set-Done
            } else {
                $what = if ($CollectIdentifier) { 'identifier' } else { 'hash' }
                Set-Result -Text "No $what CSV found on the VM. Mount its VHDX and check C:\HWID\collection.log." -Color '#F03A47'
            }

        } catch {
            Set-Result -Text "Error: $($_.Exception.Message)" -Color '#F03A47'
        } finally {
            Restore-Button
        }
    }

    [void]$script:PSInst.AddScript($workflow)
    $script:RunAsync = $script:PSInst.BeginInvoke()

    # The workflow runspace can't open a dialog of the main runspace's, so
    # the UI thread waits for the run to end and reports the CSV itself.
    $script:RunTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:RunTimer.Interval = [TimeSpan]::FromMilliseconds(500)
    $script:RunTimer.Add_Tick({
        if (-not $script:RunAsync.IsCompleted) { return }
        $script:RunTimer.Stop()
        if ($script:RunResult.CsvPath) {
            Show-CollectedDialog -Path $script:RunResult.CsvPath -Identifier:$script:RunResult.Identifier
        }
    })
    $script:RunTimer.Start()
}

function Show-CollectedDialog {
    # Where the offline CSV landed; OPEN FOLDER selects it in Explorer.
    param([Parameter(Mandatory)][string]$Path, [switch]$Identifier)
    $what   = if ($Identifier) { 'Device identifier' } else { 'Hardware hash' }
    $answer = Show-VMPilotDialog -Owner $window -Title "$what saved" `
                  -Message "The CSV is in the export folder, which you can change in Settings." `
                  -Detail $Path -PrimaryText 'OPEN FOLDER' -SecondaryText 'CLOSE' -Width 560
    if ($answer -ne 'Primary') { return }
    if (Test-Path -LiteralPath $Path) { Start-Process explorer.exe "/select,`"$Path`"" }
    else { Start-Process explorer.exe (Split-Path $Path) }
}

# --- Wire up + cleanup ----------------------------------------------------
$RunButton.Add_Click({ Start-Workflow })

# Cleanup hyperlink: opens a modal dialog with all VMs listed for selective or bulk removal
function Show-CleanupDialog {
    $dlgXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="VM Cleanup"
        Width="520" Height="560"
        WindowStartupLocation="CenterOwner"
        Background="#161616" Foreground="#FFFFFF"
        FontFamily="Segoe UI Variable, Segoe UI"
        ResizeMode="CanResize"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    $script:ThemeToken
  </Window.Resources>
  <Grid Margin="24">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <TextBlock Grid.Row="0" Text="VM Cleanup" Style="{StaticResource DialogTitle}" FontSize="22"/>
    <TextBlock Grid.Row="1" Style="{StaticResource PageSubtitle}" FontSize="12" Margin="0,4,0,16"
               Text="Select VMs to remove. Each VM is stopped, deleted from Hyper-V, and its C:\VMs\&lt;name&gt; folder is wiped."/>

    <ListBox Grid.Row="2" x:Name="VmListBox" SelectionMode="Single"/>

    <StackPanel Grid.Row="3" Orientation="Vertical" Margin="0,14,0,0">
      <CheckBox x:Name="ChkCloud" Margin="2,0,0,2"
                Content="Also remove records from Intune / Autopilot / Entra ID (by serial)"/>
      <TextBlock x:Name="ChkCloudHint" Style="{StaticResource HintText}" Margin="30,0,0,12"
                 Text="Records-only offboard keyed on each VM's BIOS serial. Opens a PowerShell window that signs in to Microsoft Graph (Intune admin required)."/>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
        <Button x:Name="BtnRemoveSelected" Content="REMOVE SELECTED" Width="170" Margin="0,0,8,0"
                Style="{StaticResource PrimaryButtonSmall}"/>
        <Button x:Name="BtnRemoveAll" Content="REMOVE ALL" Width="120" Margin="0,0,8,0"
                Style="{StaticResource DangerButtonSolid}"/>
        <Button x:Name="BtnClose" Content="CLOSE" Width="100"
                Style="{StaticResource SecondaryButton}"/>
      </StackPanel>
    </StackPanel>
  </Grid>
</Window>
"@
    $dlg = New-ThemedWindow -WindowXaml $dlgXaml
    $dlg.Owner = $window

    $VmListBox        = $dlg.FindName('VmListBox')
    $BtnRemoveSel     = $dlg.FindName('BtnRemoveSelected')
    $BtnRemoveAll     = $dlg.FindName('BtnRemoveAll')
    $BtnClose         = $dlg.FindName('BtnClose')
    $ChkCloud         = $dlg.FindName('ChkCloud')
    $ChkCloudHint     = $dlg.FindName('ChkCloudHint')

    # Cloud (tenant record) cleanup runs under the AutopilotCleanup module,
    # whose manifest requires PowerShell 7.0. Resolve a pwsh host: use the
    # current process if we're already Core, otherwise look for pwsh.exe on
    # PATH. If neither exists, the option is disabled with a why note.
    $pwshExe = if ($PSVersionTable.PSEdition -eq 'Core') {
        (Get-Process -Id $PID).Path
    } else {
        (Get-Command pwsh.exe -ErrorAction SilentlyContinue).Source
    }
    if (-not $pwshExe) {
        $ChkCloud.IsChecked = $false
        $ChkCloud.IsEnabled = $false
        $ChkCloudHint.Text  = 'Tenant cleanup needs PowerShell 7 (pwsh), which was not found. Install it from https://aka.ms/powershell to enable this.'
    }

    function Update-VmList {
        $VmListBox.Items.Clear()
        $vms = Get-VM | Sort-Object Name
        if (-not $vms) {
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.Text = '(no VMs)'
            $tb.Foreground = '#707070'
            $tb.Padding = '8,12,8,12'
            [void]$VmListBox.Items.Add($tb)
            return
        }
        foreach ($vm in $vms) {
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.Content    = ('{0,-30} {1}' -f $vm.Name, $vm.State)
            $cb.Tag        = $vm.Name
            # No Foreground here on purpose: a local value outranks the theme's
            # hover/checked trigger setters, which would freeze the row colour.
            $cb.Margin     = '8,6,8,6'
            $cb.FontFamily = 'Cascadia Mono, Consolas, Courier New'
            $cb.FontSize   = 13
            [void]$VmListBox.Items.Add($cb)
        }
    }

    function Get-CheckedNames {
        $names = @()
        foreach ($item in $VmListBox.Items) {
            if ($item -is [System.Windows.Controls.CheckBox] -and $item.IsChecked) { $names += "$($item.Tag)" }
        }
        return ,$names
    }

    function Remove-VMs {
        param([string[]]$Names)
        foreach ($n in $Names) {
            # Shared helper: only ever removes C:\VMs\<name> when it's a folder.
            Remove-VMPilotVM -Name $n
        }
    }

    # Read a VM's firmware serial from Hyper-V settings. This is the same value
    # Win32_BIOS returns inside the VM, so it's the serial Autopilot/Intune/Entra
    # registered under - the join key for tenant cleanup. Must run BEFORE the VM
    # is deleted (a removed VM can't be queried).
    function Get-VmSerial {
        param([string]$Name)
        try {
            $ms = Get-CimInstance -Namespace 'root\virtualization\v2' `
                                  -ClassName 'Msvm_VirtualSystemSettingData' `
                                  -Filter "ElementName='$Name' AND VirtualSystemType='Microsoft:Hyper-V:System:Realized'" `
                                  -ErrorAction SilentlyContinue
            return "$($ms.BIOSSerialNumber)".Trim()
        } catch { return '' }
    }

    # Launch the pwsh-only records-only offboard for the given serials.
    function Start-CloudCleanup {
        param([string[]]$Serials)
        $runner = Join-Path $PSScriptRoot 'Invoke-VMPilotCloudCleanup.ps1'
        if (-not (Test-Path $runner)) {
            [void](Show-VMPilotDialog -Title 'Cloud cleanup helper not found' `
                -Message 'Invoke-VMPilotCloudCleanup.ps1 is missing from the VM-Pilot folder, so tenant records were not touched. Reinstall the module to restore it.' `
                -Detail $runner -Width 560 -Owner $dlg)
            return
        }
        # Each serial as its own double-quoted token, comma-joined into a
        # PowerShell array literal for the -SerialNumber parameter. Strip any
        # embedded quotes defensively (Hyper-V serials never contain them).
        $serialArg = ($Serials | ForEach-Object { '"{0}"' -f ($_ -replace '"','') }) -join ','
        $argLine   = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -SerialNumber {1}' -f $runner, $serialArg
        Start-Process -FilePath $pwshExe -ArgumentList $argLine
    }

    # Shared path for both REMOVE buttons: capture serials first (if cloud
    # cleanup is on), remove locally, refresh, then offboard tenant records.
    function Invoke-Removal {
        param([string[]]$Names)
        $removeCloud = [bool]$ChkCloud.IsChecked
        $serials = @()
        if ($removeCloud) {
            foreach ($n in $Names) { $s = Get-VmSerial -Name $n; if ($s) { $serials += $s } }
        }
        Remove-VMs -Names $Names
        Update-VmList
        if ($removeCloud) {
            if ($serials.Count -eq 0) {
                [void](Show-VMPilotDialog -Title 'No serials to clean up' `
                    -Message 'The VM(s) were removed locally, but no BIOS serial could be read for any of them, so no tenant records were touched.' `
                    -Owner $dlg)
                return
            }
            Start-CloudCleanup -Serials $serials
        }
    }

    $BtnRemoveSel.Add_Click({
        $names = Get-CheckedNames
        if ($names.Count -eq 0) {
            [void](Show-VMPilotDialog -Title 'Nothing selected' `
                -Message 'No VMs are checked. Tick the ones you want removed, or use REMOVE ALL.' `
                -Owner $dlg)
            return
        }
        $msg = "Permanently remove $($names.Count) VM(s)? Each is stopped, deleted from Hyper-V, and its C:\VMs folder is wiped."
        if ($ChkCloud.IsChecked) {
            $msg += "`r`n`r`nAlso DELETE their Intune / Autopilot / Entra ID records (keyed on BIOS serial). This offboards the device from your tenant."
        }
        $ans = Show-VMPilotDialog -Title 'Confirm Cleanup' -Message $msg -Detail ($names -join "`r`n") `
            -PrimaryText 'REMOVE' -SecondaryText 'CANCEL' -Danger -Width 520 -Owner $dlg
        if ($ans -ne 'Primary') { return }
        Invoke-Removal -Names $names
    })

    $BtnRemoveAll.Add_Click({
        $names = @()
        foreach ($item in $VmListBox.Items) {
            if ($item -is [System.Windows.Controls.CheckBox]) { $names += "$($item.Tag)" }
        }
        if ($names.Count -eq 0) { return }
        $msg = "Permanently remove ALL $($names.Count) VM(s)? This includes VMs you did not create with VM-Pilot."
        if ($ChkCloud.IsChecked) {
            $msg += "`r`n`r`nAlso DELETE the Intune / Autopilot / Entra ID records for EVERY listed VM's serial. Records for non-VM-Pilot VMs will be removed too."
        }
        $ans = Show-VMPilotDialog -Title 'Confirm Remove ALL' -Message $msg -Detail ($names -join "`r`n") `
            -PrimaryText 'REMOVE ALL' -SecondaryText 'CANCEL' -Danger -Width 520 -Owner $dlg
        if ($ans -ne 'Primary') { return }
        Invoke-Removal -Names $names
    })

    $BtnClose.Add_Click({ $dlg.Close() })

    Update-VmList
    [void]$dlg.ShowDialog()
    Set-Status -Text ''
}

# --- Settings: remembered choices ------------------------------------------

function Save-CurrentChoices {
    if (-not $script:Settings.RememberLastChoices) { return }
    $script:Settings.Release   = Get-SelectedRelease
    $script:Settings.Language  = Get-SelectedLanguage
    $script:Settings.Mode      = if ($ModeOnline.IsChecked) { 'Online' } else { 'Offline' }
    $script:Settings.Cpu       = [int]$CpuSlider.Value
    $script:Settings.Ram       = [int]$RamSlider.Value
    $script:Settings.ApVersion = if ($ApV2.IsChecked) { 'v2' } else { 'v1' }
    Save-VMPilotSettings $script:Settings
}

function Restore-SavedChoices {
    $s = $script:Settings
    if (-not $s.RememberLastChoices) { return }
    $rb = $window.FindName('Rel' + ("$($s.Release)" -replace '-', '_'))
    if ($rb -and $VMPilotReleases.Contains("$($s.Release)")) { $rb.IsChecked = $true }
    if ($s.Mode -eq 'Online') { $ModeOnline.IsChecked = $true } else { $ModeOffline.IsChecked = $true }
    # The slider clamps a saved value that's outside this host's range.
    $n = 0
    if ([int]::TryParse("$($s.Cpu)", [ref]$n)) { $CpuSlider.Value = $n }
    if ([int]::TryParse("$($s.Ram)", [ref]$n)) { $RamSlider.Value = $n }
    if ($s.ApVersion -eq 'v2') { $ApV2.IsChecked = $true } else { $ApV1.IsChecked = $true }
    Update-ModeUI
}

# --- Settings: launch check for newer Windows builds -----------------------

# Refreshes Microsoft's catalog (~43 KB) off the UI thread, then redraws the
# status so a parent with newer media shows "Update available". The runspace
# only raises a flag; a UI-thread timer does the redraw (a scriptblock handed
# to the Dispatcher from another runspace runs back on that runspace's thread,
# the same trap as the wizard's old auto-close).
# State lives in $script:UpdateCheck because the timer fires after this
# function has returned. (No GetNewClosure: a closure gets its own module
# scope, where $script: and this script's functions aren't reachable.)
$script:UpdateCheck = $null
function Start-UpdateCheck {
    if (-not $script:Settings.CheckForUpdates) { return }
    if ($script:UpdateCheck) { return }   # one already running
    $sync = [hashtable]::Synchronized(@{ Done = $false })
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $sync)
    $rs.SessionStateProxy.SetVariable('CatalogScript', (Join-Path $PSScriptRoot 'VMPilotMediaCatalog.ps1'))
    $rs.SessionStateProxy.SetVariable('CacheDir', $VMPilotPaths.Catalogs)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        try { . $CatalogScript; $null = Update-VMPilotMediaCatalog -CacheDir $CacheDir *>&1 } catch { }
        $Sync.Done = $true
    })
    [void]$ps.BeginInvoke()

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(500)
    $script:UpdateCheck = @{ Sync = $sync; PS = $ps; RS = $rs; Timer = $timer }
    $timer.Add_Tick({
        $uc = $script:UpdateCheck
        if (-not $uc -or -not $uc.Sync.Done) { return }
        $uc.Timer.Stop()
        try { $uc.PS.Dispose(); $uc.RS.Dispose() } catch { }
        $script:UpdateCheck = $null
        $script:UpdateStateCache = @{}
        Update-ReleaseStatus
    })
    $timer.Start()
}

function Format-VMPilotSize {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { '{0:N1} GB' -f ($Bytes / 1GB) } elseif ($Bytes -ge 1MB) { '{0:N0} MB' -f ($Bytes / 1MB) }
    elseif ($Bytes -gt 0) { '{0:N0} KB' -f [Math]::Max(1, $Bytes / 1KB) } else { '0 KB' }
}

# --- Reset VM-Pilot --------------------------------------------------------

function Show-ResetDialog {
    <#
      Everything VM-Pilot created, by category, each with a checkbox (all on
      except the collected CSVs). RESET asks "are you sure" and then removes
      the checked categories in a runspace. Only VM-Pilot's own VMs are ever
      listed (see Get-VMPilotVMs). Returns $true when something was removed.
    #>
    param($Owner)
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Reset VM-Pilot" Width="620" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False"
        WindowStartupLocation="CenterOwner" Background="#161616" Foreground="#FFFFFF"
        FontFamily="Segoe UI Variable, Segoe UI" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    $script:ThemeToken
  </Window.Resources>
  <StackPanel Margin="24">
    <TextBlock Text="Reset VM-Pilot" Style="{StaticResource DialogTitle}" FontSize="20"/>
    <TextBlock Style="{StaticResource DialogMessage}"
               Text="Remove what VM-Pilot has created on this PC. Only VMs VM-Pilot built are listed - tagged by VM-Pilot, or running on a VM-Pilot parent VHDX. Other VMs are never touched."/>
    <Border Style="{StaticResource Card}" Margin="0,16,0,0">
      <StackPanel x:Name="CatPanel"/>
    </Border>
    <TextBox x:Name="ItemList" Style="{StaticResource OutputBox}" Margin="0,12,0,0" MaxHeight="170" TextWrapping="NoWrap"
             HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto"/>
    <TextBlock x:Name="ResetStatus" FontSize="12" Foreground="#C0C0C0" TextWrapping="Wrap" Margin="0,14,0,0" Visibility="Collapsed"/>
    <ProgressBar x:Name="ResetBar" Height="4" IsIndeterminate="True" Margin="0,8,0,0" Visibility="Collapsed"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,20,0,0">
      <Button x:Name="BtnCancel" Content="CLOSE" Style="{StaticResource SecondaryButton}" MinWidth="110" Margin="0,0,8,0" IsCancel="True"/>
      <Button x:Name="BtnReset" Content="RESET" Style="{StaticResource DangerButtonSolid}" MinWidth="130" Height="36"/>
    </StackPanel>
  </StackPanel>
</Window>
"@
    $dlg = New-ThemedWindow -WindowXaml $x
    if ($Owner) { $dlg.Owner = $Owner }
    $catPanel = $dlg.FindName('CatPanel');   $itemList = $dlg.FindName('ItemList')
    $status   = $dlg.FindName('ResetStatus'); $bar      = $dlg.FindName('ResetBar')
    $btnReset = $dlg.FindName('BtnReset');    $btnCancel = $dlg.FindName('BtnCancel')
    # Handlers below run while this function is still inside ShowDialog, so
    # they see its locals. Anything a later timer tick needs goes in $state.
    $state    = @{ Inventory = @(); Boxes = @{}; Removed = $false; Job = $null }

    $refreshList = {
        $lines = foreach ($c in $state.Inventory) {
            if (-not $state.Boxes[$c.Key].IsChecked -or $c.Count -eq 0) { continue }
            "$($c.Label):"; $c.Items | ForEach-Object { "  $_" }
        }
        $itemList.Text = if ($lines) { $lines -join "`r`n" } else { 'Nothing selected.' }
        $btnReset.IsEnabled = [bool]($state.Inventory | Where-Object { $state.Boxes[$_.Key].IsChecked -and $_.Count -gt 0 })
    }

    $load = {
        $state.Inventory = @(Get-VMPilotInventory)
        $catPanel.Children.Clear(); $state.Boxes = @{}
        foreach ($c in $state.Inventory) {
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.Margin    = '0,4,0,4'
            $cb.Content   = if ($c.Count) { "$($c.Label)  -  $($c.Count) item$(if ($c.Count -ne 1) {'s'})$(if ($c.Bytes) { ', ' + (Format-VMPilotSize $c.Bytes) })" } else { "$($c.Label)  -  none" }
            $cb.IsChecked = $c.Default -and $c.Count -gt 0
            $cb.IsEnabled = $c.Count -gt 0
            $cb.Add_Click($refreshList)
            [void]$catPanel.Children.Add($cb)
            $state.Boxes[$c.Key] = $cb
        }
        & $refreshList
    }

    $btnReset.Add_Click({
        $keys = @($state.Inventory | Where-Object { $state.Boxes[$_.Key].IsChecked -and $_.Count -gt 0 } | ForEach-Object Key)
        if (-not $keys) { return }
        $summary = ($state.Inventory | Where-Object { $keys -contains $_.Key } |
                    ForEach-Object { "$($_.Label): $($_.Count)$(if ($_.Bytes) { ' (' + (Format-VMPilotSize $_.Bytes) + ')' })" }) -join "`r`n"
        $ans = Show-VMPilotDialog -Title 'Are you sure?' -Owner $dlg -Danger -Width 520 `
            -Message 'This permanently deletes everything listed below. It cannot be undone. Rebuilding parents means downloading Windows media again.' `
            -Detail $summary -PrimaryText 'YES, RESET' -SecondaryText 'CANCEL'
        if ($ans -ne 'Primary') { return }

        $btnReset.IsEnabled = $false; $btnCancel.IsEnabled = $false
        foreach ($cb in $state.Boxes.Values) { $cb.IsEnabled = $false }
        $status.Visibility = 'Visible'; $status.Foreground = '#C0C0C0'; $status.Text = 'Resetting…'
        $bar.Visibility = 'Visible'

        # Off the UI thread: stopping VMs and deleting multi-GB files can take
        # a while. Progress comes back through $sync, read by a UI timer.
        $sync = [hashtable]::Synchronized(@{ Text = 'Resetting…'; Done = $false; Failed = @(); Error = $null })
        $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
        foreach ($kv in @{ Sync = $sync; StateScript = (Join-Path $PSScriptRoot 'VMPilotState.ps1'); Inv = $state.Inventory; Keys = $keys }.GetEnumerator()) {
            $rs.SessionStateProxy.SetVariable($kv.Key, $kv.Value)
        }
        $ps = [powershell]::Create(); $ps.Runspace = $rs
        [void]$ps.AddScript({
            try {
                . $StateScript
                $Sync.Failed = @(Invoke-VMPilotReset -Inventory $Inv -Keys $Keys -Progress { param($t) $Sync.Text = $t })
            } catch { $Sync.Error = $_.Exception.Message }
            $Sync.Done = $true
        })
        [void]$ps.BeginInvoke()

        $timer = New-Object System.Windows.Threading.DispatcherTimer
        $timer.Interval = [TimeSpan]::FromMilliseconds(300)
        $state.Job = @{ Sync = $sync; PS = $ps; RS = $rs; Timer = $timer }
        $timer.Add_Tick({
            $job = $state.Job
            if (-not $job) { return }
            $status.Text = $job.Sync.Text
            if (-not $job.Sync.Done) { return }
            $job.Timer.Stop()
            try { $job.PS.Dispose(); $job.RS.Dispose() } catch { }
            $state.Job = $null
            $bar.Visibility = 'Collapsed'
            $state.Removed = $true
            if ($job.Sync.Error) {
                $status.Foreground = '#F03A47'; $status.Text = "Reset stopped: $($job.Sync.Error)"
            } elseif ($job.Sync.Failed.Count) {
                $status.Foreground = '#F03A47'
                $status.Text = "Reset finished, but these couldn't be removed (in use?): $($job.Sync.Failed -join '; ')"
            } else {
                $status.Foreground = '#3FB950'; $status.Text = 'Reset complete.'
            }
            $btnCancel.IsEnabled = $true
            & $load
        })
        $timer.Start()
    })

    # Closing mid-reset would orphan the runspace and the timer.
    $dlg.Add_Closing({ param($s, $e) if ($state.Job) { $e.Cancel = $true } })
    $dlg.Add_Loaded({
        $itemList.Text = 'Looking for what VM-Pilot created…'
        # Typed priority: a plain string would be passed to $load as an argument.
        $dlg.Dispatcher.BeginInvoke([Action]$load, [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null
    })
    [void]$dlg.ShowDialog()
    $state.Removed
}

# --- Settings dialog -------------------------------------------------------

function Show-SettingsDialog {
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Settings" Width="520" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False"
        WindowStartupLocation="CenterOwner" Background="#161616" Foreground="#FFFFFF"
        FontFamily="Segoe UI Variable, Segoe UI" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    $script:ThemeToken
  </Window.Resources>
  <StackPanel Margin="24">
    <TextBlock Text="Settings" Style="{StaticResource DialogTitle}" FontSize="20"/>

    <TextBlock Text="GENERAL" Style="{StaticResource FieldLabel}" Margin="2,20,0,8"/>
    <CheckBox x:Name="ChkRemember" Content="Remember my last choices"/>
    <TextBlock Style="{StaticResource HintText}" Margin="26,2,0,10"
               Text="Release, language, mode, CPU, RAM and AutoPilot version come back next time VM-Pilot opens."/>
    <CheckBox x:Name="ChkUpdates" Content="Check for newer Windows builds"/>
    <TextBlock Style="{StaticResource HintText}" Margin="26,2,0,0"
               Text="When VM-Pilot opens, it checks Microsoft's media catalog and marks a parent built from older media as Update available. Microsoft only refreshes the newest release."/>

    <TextBlock Text="NETWORK SWITCH" Style="{StaticResource FieldLabel}" Margin="2,22,0,8"/>
    <Grid>
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="8"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <ComboBox x:Name="SwitchBox" Grid.Column="0"/>
      <Button x:Name="BtnNewSwitch" Grid.Column="2" Content="CREATE…" Style="{StaticResource SecondaryButton}" MinWidth="100"/>
    </Grid>
    <TextBlock x:Name="SwitchHint" Style="{StaticResource HintText}" Margin="2,6,0,0"/>

    <TextBlock Text="EXPORT FOLDER" Style="{StaticResource FieldLabel}" Margin="2,22,0,8"/>
    <Grid>
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="8"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <!-- Height and text inset match SwitchBox above, so the two rows line up.
           The themed TextBox applies Padding twice (content host margin, then
           inside the host) plus 2px, so 5 lands the text at SwitchBox's 14. -->
      <TextBox x:Name="ExportBox" Grid.Column="0" IsReadOnly="True"
               Height="40" Padding="5,0" VerticalContentAlignment="Center"/>
      <Button x:Name="BtnExport" Grid.Column="2" Content="BROWSE…" Style="{StaticResource SecondaryButton}" MinWidth="100"/>
    </Grid>
    <TextBlock Style="{StaticResource HintText}" Margin="2,6,0,0"
               Text="Offline collection saves the hash or identifier CSV here."/>

    <TextBlock Text="STORAGE" Style="{StaticResource FieldLabel}" Margin="2,22,0,8"/>
    <Border Style="{StaticResource Card}">
      <TextBlock x:Name="StorageText" FontSize="12" Foreground="#C0C0C0" TextWrapping="Wrap" Text="Calculating…"/>
    </Border>

    <TextBlock Text="RESET" Style="{StaticResource FieldLabel}" Margin="2,22,0,8"/>
    <TextBlock Style="{StaticResource DialogMessage}" Margin="0,0,0,12"
               Text="Remove everything VM-Pilot created on this PC - its VMs, parent VHDXs, downloaded media, catalogs and settings. You choose what's included, and confirm before anything is deleted."/>
    <Button x:Name="BtnResetAll" Content="RESET VM-PILOT…" Style="{StaticResource DangerButtonSolid}"
            HorizontalAlignment="Left" MinWidth="170" Height="36"/>

    <Button x:Name="BtnClose" Content="CLOSE" Style="{StaticResource SecondaryButton}" MinWidth="100"
            HorizontalAlignment="Right" Margin="0,24,0,0" IsCancel="True"/>
  </StackPanel>
</Window>
"@
    $dlg = New-ThemedWindow -WindowXaml $x
    $dlg.Owner = $window
    $chkRemember = $dlg.FindName('ChkRemember'); $chkUpdates = $dlg.FindName('ChkUpdates')
    $storage     = $dlg.FindName('StorageText')
    $chkRemember.IsChecked = [bool]$script:Settings.RememberLastChoices
    $chkUpdates.IsChecked  = [bool]$script:Settings.CheckForUpdates

    # Changes apply and save immediately; there's no separate SAVE step.
    # Handlers run while this function is inside ShowDialog, so they see its
    # locals and the script's functions and $script: state directly.
    $chkRemember.Add_Click({
        $script:Settings.RememberLastChoices = [bool]$chkRemember.IsChecked
        Save-VMPilotSettings $script:Settings
        Save-CurrentChoices
    })
    $chkUpdates.Add_Click({
        $script:Settings.CheckForUpdates = [bool]$chkUpdates.IsChecked
        Save-VMPilotSettings $script:Settings
        $script:UpdateStateCache = @{}
        Update-ReleaseStatus
        if ($script:Settings.CheckForUpdates) { Start-UpdateCheck }
    })

    # Network switch: every switch labelled by kind, the one new VMs will use
    # selected. Picking one saves it at once, like the checkboxes.
    $switchBox  = $dlg.FindName('SwitchBox')
    $switchHint = $dlg.FindName('SwitchHint')
    $swState    = @{ Filling = $false }
    $showSwitchHint = {
        $s = if ($switchBox.SelectedItem) { $switchBox.SelectedItem.Tag }
        if (-not $s) {
            $switchHint.Foreground = '#E3B341'
            $switchHint.Text = 'No switch can reach the internet, so VMs can''t enroll. CREATE… makes an External switch on this PC''s network adapter.'
            return
        }
        $switchHint.Foreground = if ($s.Internet) { '#909090' } else { '#E3B341' }
        $switchHint.Text = switch ($s.Kind) {
            'NAT'      { 'Shares this PC''s connection through NAT. Right for most networks, including Wi-Fi and VPN.' }
            'External' { 'VMs join your physical network and get their own address from it. Use when NAT is blocked or VMs must reach on-premises servers.' }
            'Internal' { 'Host and VMs only. VMs reach the internet only if NAT has been set up for this switch; otherwise AutoPilot fails.' }
            default    { 'Isolated: VMs can''t reach this PC or the internet, so AutoPilot fails.' }
        }
    }
    $fillSwitches = {
        $swState.Filling = $true
        $switchBox.Items.Clear()
        $list = @(); try { $list = @(Get-VMPilotSwitches) } catch { }
        foreach ($s in $list) {
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = $s.Label; $item.Tag = $s
            [void]$switchBox.Items.Add($item)
        }
        $cur = Resolve-VMPilotSwitch -Preferred $script:Settings.Switch -Switches $list
        $switchBox.SelectedItem = if ($cur) { @($switchBox.Items) | Where-Object { $_.Tag.Name -eq $cur.Name } | Select-Object -First 1 }
        $swState.Filling = $false
        & $showSwitchHint
    }
    $switchBox.Add_SelectionChanged({
        if ($swState.Filling) { return }
        if ($switchBox.SelectedItem) {
            $script:Settings.Switch = $switchBox.SelectedItem.Tag.Name
            Save-VMPilotSettings $script:Settings
        }
        & $showSwitchHint
    })
    $dlg.FindName('BtnNewSwitch').Add_Click({
        $new = New-VMPilotExternalSwitchInteractive -Owner $dlg
        if ($new) {
            $script:Settings.Switch = $new
            Save-VMPilotSettings $script:Settings
            & $fillSwitches
        }
    })
    & $fillSwitches

    # Export folder: picked with the folder browser, saved at once.
    $exportBox = $dlg.FindName('ExportBox')
    $exportBox.Text = Get-VMPilotExportFolder -Settings $script:Settings
    $dlg.FindName('BtnExport').Add_Click({
        Add-Type -AssemblyName System.Windows.Forms
        $fb = New-Object System.Windows.Forms.FolderBrowserDialog
        $fb.Description = 'Folder for collected hash and identifier CSVs'
        $fb.ShowNewFolderButton = $true
        if (Test-Path -LiteralPath $exportBox.Text -PathType Container) { $fb.SelectedPath = $exportBox.Text }
        if ($fb.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $script:Settings.ExportFolder = $fb.SelectedPath
            Save-VMPilotSettings $script:Settings
            $exportBox.Text = $fb.SelectedPath
            & $showStorage
        }
    })

    $showStorage = {
        $inv = @(Get-VMPilotInventory)
        $storage.Text = ($inv | Where-Object { $_.Key -ne 'Settings' } | ForEach-Object {
            $size = if ($_.Bytes) { ", $(Format-VMPilotSize $_.Bytes)" } else { '' }
            "$($_.Label): $($_.Count)$size"
        }) -join "`n"
    }

    $dlg.FindName('BtnResetAll').Add_Click({
        if (Show-ResetDialog -Owner $dlg) {
            # Settings may have been deleted: fall back to defaults in memory.
            $script:Settings = Get-VMPilotSettings
            $chkRemember.IsChecked = [bool]$script:Settings.RememberLastChoices
            $chkUpdates.IsChecked  = [bool]$script:Settings.CheckForUpdates
            $exportBox.Text        = Get-VMPilotExportFolder -Settings $script:Settings
            Update-GroupTagList
            $script:UpdateStateCache = @{}
            Update-ReleaseStatus
            & $fillSwitches
            & $showStorage
        }
    })
    $dlg.FindName('BtnClose').Add_Click({ $dlg.Close() })
    $dlg.Add_Loaded({ $dlg.Dispatcher.BeginInvoke([Action]$showStorage, [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null })
    [void]$dlg.ShowDialog()
}

$SettingsButton = $window.FindName('SettingsButton')
$SettingsButton.Add_Click({ Show-SettingsDialog })

$CleanupButton.Add_Click({ Show-CleanupDialog; $script:UpdateStateCache = @{}; Update-ReleaseStatus })

# Keep the language list, status line and SETUP label in step with the
# release segments and the language picked.
foreach ($r in $script:SupportedReleases) {
    $window.FindName('Rel' + ($r -replace '-', '_')).Add_Checked({ Update-LanguageList; Update-ReleaseStatus })
}
$script:UpdatingLanguages = $false
$LanguageBox.Add_SelectionChanged({ if (-not $script:UpdatingLanguages) { Update-ReleaseStatus } })

# Guided media download + parent-VHDX build. Refresh on return: the wizard may
# have just built the parent this line reports on.
$IsoWizardButton.Add_Click({ Show-Win11IsoWizard; $script:UpdateStateCache = @{}; Update-ReleaseStatus })

# Open Intune AutoPilot devices page in the default browser
$IntuneButton.Add_Click({
    try { Start-Process $script:IntuneAutopilotUrl -ErrorAction Stop }
    catch { Set-Status -Text "Failed to open browser: $($_.Exception.Message)" }
})

# Exit: close the host GUI (Closing handler still cleans up runspace/PSInst)
$ExitButton.Add_Click({ $window.Close() })

$window.Add_Closing({
    if ($script:HostTimer) { $script:HostTimer.Stop() }
    if ($script:RunTimer)  { $script:RunTimer.Stop() }
    Save-CurrentChoices
    if ($script:PSInst)   { try { $script:PSInst.Stop() | Out-Null; $script:PSInst.Dispose() } catch { } }
    if ($script:Runspace) { try { $script:Runspace.Close(); $script:Runspace.Dispose() } catch { } }
})

# Fill LANGUAGE and paint the initial release status + SETUP label before the
# window is shown, so the first frame already tells the user which release is
# selected and whether its parent VHDX exists.
Restore-SavedChoices
Update-GroupTagList
Update-LanguageList -Prefer $(if ($script:Settings.RememberLastChoices) { "$($script:Settings.Language)" })
Update-ReleaseStatus
# Background catalog refresh; redraws the status if a parent is now outdated.
Start-UpdateCheck

# Host memory and disk: repaint as RAM moves, re-read every 5 seconds since
# free memory and space change while VMs run and media downloads.
$RamSlider.Add_ValueChanged({ Update-HostStatus })
$script:HostTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:HostTimer.Interval = [TimeSpan]::FromSeconds(5)
$script:HostTimer.Add_Tick({ Update-HostStatus -Refresh })
$script:HostTimer.Start()

[void]$window.ShowDialog()
