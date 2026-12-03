#import "SCSidebarItemCell.h"
#import "SCMusicStyle.h"
#import "SCProfileAvatar.h"

@implementation SCSidebarItemCell

#pragma mark - Public Methods

- (void)showTitle:(NSString *)title symbol:(NSString *)symbol profile:(BOOL)profile {
    self.backgroundColor = UIColor.clearColor;
    UIView *selectedBg = [UIView new];
    selectedBg.backgroundColor = [SCColor.surfaceElevated colorWithAlphaComponent:0.7];
    self.selectedBackgroundView = selectedBg;

    UIListContentConfiguration *row = [UIListContentConfiguration subtitleCellConfiguration];
    row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, SCSpacingLG, 0, SCSpacingMD);
    row.imageToTextPadding = SCSpacingMD;
    row.text = profile ? SCUser.current.nickname : title;
    row.textProperties.font = profile ? SCTypography.sectionTitle : SCTypography.rowTitle;
    row.textProperties.color = SCColor.textPrimary;
    row.secondaryText = profile ? @"View profile" : nil;
    row.secondaryTextProperties.font = SCTypography.caption;
    row.secondaryTextProperties.color = SCColor.textSecondary;
    row.image = profile ? SCProfileAvatar(SCUser.current.nickname, SCUser.current.photo, 46)
                        : [SCIcon symbolNamed:symbol pointSize:20 weight:UIImageSymbolWeightMedium];
    row.imageProperties.tintColor = profile ? SCColor.warmAccent : SCColor.textSecondary;
    self.contentConfiguration = row;
    self.accessoryType = profile ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    self.accessibilityTraits |= UIAccessibilityTraitButton;
}

@end
